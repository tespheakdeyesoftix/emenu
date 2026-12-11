import { productBulkFields } from "../../../shared/productBulkEdit";
import { businessRevenueGroups } from "./posRevenueGroups";
import { publicMenuVersionStatement } from "./catalogCache";

export async function applyProductBulkEdit(
  db: D1Database,
  business: string,
  products: string[],
  body: Record<string, unknown>,
) {
  const bad = (error: string) => Response.json({ error }, { status: 400 });
  const changes =
    body.changes === undefined
      ? [{ field: body.field, value: body.value }]
      : body.changes;
  if (
    !Array.isArray(changes) ||
    !changes.length ||
    changes.length > productBulkFields.length
  )
    return bad("Choose at least one editable field");
  const fields = new Set<string>(),
    assignments: string[] = [],
    values: unknown[] = [business, JSON.stringify(products)];
  for (const change of changes) {
    if (!change || typeof change !== "object")
      return bad("Choose valid field changes");
    const metadata = productBulkFields.find(
      (item) => item.field === change.field,
    );
    if (!metadata || fields.has(metadata.field))
      return bad("Choose distinct editable product fields");
    fields.add(metadata.field);
    let value: unknown = change.value;
    if (metadata.nullable && (value === null || value === "")) value = null;
    else if (metadata.type === "boolean") {
      if (typeof value !== "boolean") return bad("Value must be a boolean");
      value = Number(value);
    } else if (metadata.type === "select") {
      if (
        typeof value !== "string" ||
        !metadata.options?.some((option) => option.value === value)
      )
        return bad("Choose a valid value for " + metadata.field);
    } else if (metadata.type === "number") {
      if (
        typeof value !== "number" ||
        !Number.isFinite(value) ||
        (metadata.integer && !Number.isSafeInteger(value)) ||
        value < (metadata.min ?? -Infinity) ||
        value > (metadata.max ?? Infinity)
      )
        return bad("Enter a valid number for " + metadata.field);
    } else {
      if (typeof value !== "string") return bad("Value must be text");
      const text = value.trim();
      if (
        (metadata.required && !text) ||
        text.length > (metadata.maxLength ?? 80)
      )
        return bad("Enter a valid value for " + metadata.field);
      value = text;
    }
    if (
      metadata.source === "categories" &&
      !(await db
        .prepare("SELECT id FROM categories WHERE business_id=? AND id=?")
        .bind(business, value)
        .first())
    )
      return bad("Choose a category belonging to this business");
    if (
      metadata.source === "revenueGroups" &&
      !(await businessRevenueGroups(db, business)).groups.some(
        (group) => group.id === value && group.enabled,
      )
    )
      return bad("Choose an enabled revenue group belonging to this business");
    values.push(value);
    assignments.push(`${metadata.field}=?${values.length}`);
    if (metadata.field === "name_km")
      assignments.push(`name=?${values.length}`);
  }
  // No writes occur until every field has passed validation.
  await db.batch([
    db
      .prepare(
        `UPDATE products SET ${assignments.join(",")},updated_at=CURRENT_TIMESTAMP WHERE business_id=?1 AND id IN (SELECT value FROM json_each(?2)) AND deleted_at IS NULL`,
      )
      .bind(...values),
    publicMenuVersionStatement(db, business),
  ]);
  return Response.json({
    ok: true,
    matched: products.length,
    fields: [...fields],
  });
}
