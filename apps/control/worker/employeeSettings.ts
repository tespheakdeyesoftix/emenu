import {
  employeeSettingKeys,
  type EmployeeSetting,
  type EmployeeSettingCategory,
  type EmployeeSettings,
} from "../../../shared/employees";
import {
  bodyOf,
  boolean,
  conflict,
  digest,
  invalid,
  missing,
  newId,
  optionalText,
  respond,
  sql,
  string,
} from "./posApiCore";

export async function readEmployeeSettings(db: D1Database, businessId: string) {
  const encoded = await sql(
    db,
    "SELECT employee_settings_json FROM businesses WHERE id=?",
    businessId,
  ).first<string>("employee_settings_json");
  if (encoded === null) missing("Business");
  const stored: Partial<EmployeeSettings> = JSON.parse(encoded);
  const settings = Object.fromEntries(
    employeeSettingKeys.map((key) => [key, stored[key] ?? []]),
  ) as EmployeeSettings;
  return { settings, encoded };
}

export async function manageEmployeeSettings(
  request: Request,
  db: D1Database,
  actor: { businessId: string; userId: string },
  category: EmployeeSettingCategory,
  id?: string,
) {
  const { settings, encoded } = await readEmployeeSettings(
    db,
    actor.businessId,
  );
  const revision = await digest(encoded);
  const items = settings[category];
  if (request.method === "GET" && !id) return respond({ items, revision });
  if (request.method !== (id ? "PATCH" : "POST"))
    return respond({ error: "Method not allowed" }, 405);

  const body = await bodyOf(request);
  if (body.revision !== revision)
    conflict("Employee settings changed. Reload and try again.");
  const existing = id ? items.find((item) => item.id === id) : undefined;
  if (id && !existing) missing("Employee setting");
  const next: EmployeeSetting = {
    id: existing?.id ?? newId("est"),
    name: string(body.name, "name"),
    description: optionalText(body.description, "description"),
    isActive:
      body.isActive === undefined
        ? (existing?.isActive ?? true)
        : boolean(body.isActive, "active flag"),
  };
  if (
    items.some(
      (item) =>
        item.id !== id && item.name.toLowerCase() === next.name.toLowerCase(),
    )
  )
    conflict("An option with this name already exists.");
  settings[category] = [...items.filter((item) => item.id !== id), next];
  const updated = JSON.stringify(settings);
  const result = await sql(
    db,
    `UPDATE businesses SET employee_settings_json=?
    WHERE id=? AND employee_settings_json=? AND EXISTS (
      SELECT 1 FROM memberships WHERE business_id=? AND user_id=? AND role='owner'
    )`,
    updated,
    actor.businessId,
    encoded,
    actor.businessId,
    actor.userId,
  ).run();
  if (!result.meta.changes)
    conflict("Employee settings or your access changed. Reload and try again.");
  return respond(
    { items: settings[category], revision: await digest(updated) },
    id ? 200 : 201,
  );
}
