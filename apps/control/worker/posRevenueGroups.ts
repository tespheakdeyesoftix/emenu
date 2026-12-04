import {
  defaultRevenueGroups,
  type RevenueGroup,
} from "../../../shared/revenueGroups";
import {
  bodyOf,
  boolean,
  conflict,
  invalid,
  missing,
  newId,
  recordId,
  respond,
  sql,
  string,
} from "./posApiCore";

export async function businessRevenueGroups(
  db: D1Database,
  businessId: string,
) {
  const json = await sql(
    db,
    "SELECT selling_settings_json FROM businesses WHERE id=?",
    businessId,
  ).first<string>("selling_settings_json");
  if (json == null) missing("Business");
  const groups: RevenueGroup[] =
    JSON.parse(json).revenue_groups ??
    defaultRevenueGroups.map((group) => ({ ...group }));
  return { json, groups };
}
async function revision(json: string) {
  return [
    ...new Uint8Array(
      await crypto.subtle.digest("SHA-256", new TextEncoder().encode(json)),
    ),
  ]
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}
export async function productRevenueGroup(
  db: D1Database,
  businessId: string,
  value: unknown,
  existing?: string,
) {
  const id = recordId(value === undefined ? existing : value, "revenue group"),
    { groups } = await businessRevenueGroups(db, businessId);
  if (
    !groups.some(
      (group) => group.id === id && (group.enabled || group.id === existing),
    )
  )
    invalid("Select an active revenue group from this business");
  return id;
}
export async function categoryDefaultRevenueGroup(
  db: D1Database,
  businessId: string,
  value: unknown,
  existing?: string | null,
): Promise<string | null> {
  if (value === undefined) return existing ?? null;
  if (value === null || (typeof value === "string" && !value.trim())) return null;
  return productRevenueGroup(db, businessId, value, existing ?? undefined);
}
export async function manageRevenueGroups(
  request: Request,
  db: D1Database,
  businessId: string,
  id?: string,
) {
  const saved = await businessRevenueGroups(db, businessId),
    current = id ? saved.groups.find((group) => group.id === id) : null;
  if (id && !current) missing("Revenue group");
  const view = async () => {
    const value = await businessRevenueGroups(db, businessId);
    return {
      revenue_groups: value.groups,
      revision: await revision(value.json),
    };
  };
  if (request.method === "GET")
    return respond(
      id
        ? { revenue_group: current, revision: await revision(saved.json) }
        : await view(),
    );
  if (
    (!id && request.method !== "POST") ||
    (id && !["PATCH", "DELETE"].includes(request.method))
  )
    return respond(
      { error: "Method not allowed", code: "METHOD_NOT_ALLOWED" },
      405,
    );
  const body = await bodyOf(request);
  if (body.business_id !== undefined && body.business_id !== businessId)
    invalid("Use the current business");
  if (body.revision !== (await revision(saved.json)))
    conflict("Revenue groups changed. Refresh and retry.");
  const removing = request.method === "DELETE";
  const group: RevenueGroup | undefined = removing
    ? undefined
    : {
        id: id ?? newId("rg"),
        name: string(
          body.name === undefined ? current?.name : body.name,
          "revenue group name",
          100,
        ),
        enabled: boolean(
          body.enabled === undefined
            ? (current?.enabled ?? true)
            : body.enabled,
          "enabled",
        ),
      };
  if (
    group &&
    saved.groups.some(
      (row) =>
        row.id !== id && row.name.toLowerCase() === group.name.toLowerCase(),
    )
  )
    invalid("A revenue group with this name already exists");
  if (!id && saved.groups.length >= 200)
    invalid("A business can have up to 200 revenue groups");
  const groups = removing
    ? saved.groups.filter((group) => group.id !== id)
    : current
      ? saved.groups.map((row) => (row.id === id ? group! : row))
      : [...saved.groups, group!];
  if (!groups.some((group) => group.enabled))
    invalid("Keep at least one active revenue group");
  const inUse = `EXISTS(SELECT 1 FROM categories WHERE business_id=?1 AND default_revenue_group=?4)
    OR EXISTS(SELECT 1 FROM products WHERE business_id=?1 AND revenue_group=?4)
    OR EXISTS(SELECT 1 FROM sale_products line JOIN sales sale ON sale.id=line.sale_id WHERE sale.business_id=?1 AND line.revenue_group=?4)`;
  const result = await sql(
    db,
    `UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.revenue_groups',json(?2)),
      menu_cache_version=menu_cache_version+1,updated_at=CURRENT_TIMESTAMP
    WHERE id=?1 AND selling_settings_json=?3${removing ? ` AND NOT (${inUse})` : ""}`,
    businessId,
    JSON.stringify(groups),
    saved.json,
    ...(removing ? [id!] : []),
  ).run();
  if (!result.meta.changes) {
    if (
      removing &&
      (await sql(
        db,
        `SELECT 1 WHERE ${inUse}`,
        businessId,
        null,
        null,
        id,
      ).first())
    )
      conflict(
        "This revenue group is used by categories, products or sale lines. Disable it instead of deleting it.",
      );
    conflict("Revenue groups changed. Refresh and retry.");
  }
  const updated = await view();
  return respond(
    {
      ...updated,
      ...(removing
        ? { deleted: true }
        : {
            revenue_group: updated.revenue_groups.find(
              (row) => row.id === group!.id,
            ),
          }),
    },
    id ? 200 : 201,
  );
}
