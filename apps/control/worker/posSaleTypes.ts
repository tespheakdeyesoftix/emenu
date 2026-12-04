import {
  defaultSaleTypes,
  enabledProfileSaleTypes,
  type SaleType,
} from "../../../shared/saleTypes";
import {
  bodyOf,
  boolean,
  conflict,
  invalid,
  list,
  missing,
  object,
  respond,
  sql,
  string,
  type Guard,
  type ProfileConfig,
} from "./posApiCore";

export async function businessSaleTypes(db: D1Database, businessId: string) {
  const json = await sql(
    db,
    "SELECT selling_settings_json FROM businesses WHERE id=?",
    businessId,
  ).first<string>("selling_settings_json");
  if (json == null) missing("Business");
  const settings = JSON.parse(json);
  const types: SaleType[] = (settings.sale_types ?? defaultSaleTypes).map(
    (type: SaleType) => ({
      ...type,
      require_table: type.require_table ?? false,
    }),
  );
  return { json, types };
}
function codeOf(value: unknown) {
  if (typeof value !== "string" || !/^[a-z][a-z0-9_]{0,39}$/.test(value))
    invalid(
      "Sale type code must start with a lowercase letter and contain only lowercase letters, digits or underscores (up to 40 characters)",
    );
  return value;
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
// Used inside the profile write as well as during validation, so a concurrent
// business settings change cannot leave a profile pointing at a disabled type.
export function unavailableDefaultSaleType(config: string, business: string) {
  return `${config} IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM businesses b,json_each(b.selling_settings_json,'$.sale_types') type
    WHERE b.id=${business} AND json_extract(type.value,'$.enabled')=1
      AND json_extract(type.value,'$.code')=COALESCE(json_extract(${config},'$.default_sale_type'),'dine_in')
      AND (json_extract(${config},'$.allowed_sale_types') IS NULL OR EXISTS (
        SELECT 1 FROM json_each(${config},'$.allowed_sale_types') allowed
        WHERE allowed.value=json_extract(type.value,'$.code')
      ))
  )`;
}
export async function readProfileSaleTypes(
  db: D1Database,
  businessId: string,
  input: Record<string, unknown>,
  saved?: ProfileConfig,
) {
  const { types } = await businessSaleTypes(db, businessId);
  const value =
    input.allowed_sale_types === undefined
      ? saved?.allowed_sale_types
      : input.allowed_sale_types;
  let allowed: string[] | null = null;
  if (value != null) {
    allowed = list(value, "allowed_sale_types", 50).map(codeOf);
    if (!allowed.length || new Set(allowed).size !== allowed.length)
      invalid(
        "Choose at least one distinct allowed sale type, or allow all enabled sale types",
      );
    if (allowed.some((code) => !types.some((type) => type.code === code)))
      invalid("Choose allowed sale types from this business");
  }
  const choices = enabledProfileSaleTypes(types, allowed);
  const code =
    input.default_sale_type === undefined
      ? (saved?.default_sale_type ?? choices[0]?.code)
      : codeOf(input.default_sale_type);
  if (!code || !choices.some((type) => type.code === code))
    invalid("Choose an enabled default sale type allowed by this POS profile");
  return { default_sale_type: code, allowed_sale_types: allowed };
}
export async function chooseSaleType(
  db: D1Database,
  businessId: string,
  value: unknown,
  fallback: string | undefined,
  existing?: string,
  offline = false,
  allowed?: readonly string[] | null,
) {
  const { json, types } = await businessSaleTypes(db, businessId);
  const code =
    value === undefined ? (existing ?? fallback ?? "dine_in") : codeOf(value);
  const type = types.find((type) => type.code === code);
  if (!type || (code !== existing && !offline &&
      (!type.enabled || (allowed != null && !allowed.includes(code))))) {
    invalid("Choose an enabled sale type allowed by this POS profile");
  }
  return { code, json, requireTable: type.require_table };
}
export function guardSaleTypes(guard: Guard, businessId: string, json: string) {
  guard.query +=
    " AND EXISTS (SELECT 1 FROM businesses WHERE id=? AND selling_settings_json=?)";
  guard.params.push(businessId, json);
}
export const saleTypeNameSql = (sale = "s") => `COALESCE((
  SELECT json_extract(type.value,'$.name') FROM businesses business,
    json_each(business.selling_settings_json,'$.sale_types') type
  WHERE business.id=${sale}.business_id AND json_extract(type.value,'$.code')=${sale}.sale_type
),${sale}.sale_type)`;

export async function manageSaleTypes(
  request: Request,
  db: D1Database,
  businessId: string,
) {
  const saved = await businessSaleTypes(db, businessId);
  if (request.method === "GET")
    return respond({
      sale_types: saved.types,
      revision: await revision(saved.json),
    });
  if (request.method !== "PUT")
    return respond(
      { code: "METHOD_NOT_ALLOWED", error: "Method not allowed" },
      405,
    );
  const body = await bodyOf(request);
  if (body.business_id !== undefined && body.business_id !== businessId)
    invalid("Use the current business");
  if (body.revision !== (await revision(saved.json)))
    conflict("Sale types changed. Refresh and retry.");
  const types = list(body.sale_types, "sale_types", 50).map((value, index) => {
    const row = object(value);
    return {
      code: codeOf(row.code),
      name: string(row.name, "sale type name", 80),
      enabled: boolean(row.enabled, "enabled"),
      require_table:
        row.require_table === undefined
          ? (saved.types.find((type) => type.code === row.code)
              ?.require_table ?? false)
          : boolean(row.require_table, "require_table"),
      sort_order: index,
    };
  });
  if (!types.length || !types.some((type) => type.enabled))
    invalid("Keep at least one enabled sale type");
  if (new Set(types.map((type) => type.code)).size !== types.length)
    invalid("Sale type codes must be unique");
  if (
    saved.types.some((type) => !types.some((next) => next.code === type.code))
  )
    invalid(
      "Keep existing sale type codes. Disable unused sale types instead of deleting them.",
    );
  const json = JSON.stringify(types);
  const invalidDefault = `EXISTS (
    SELECT 1 FROM pos_profiles p,json_each(json_array(p.config_json,p.pending_config_json)) config
    WHERE p.business_id=?1 AND config.value IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM json_each(?2) type WHERE json_extract(type.value,'$.enabled')=1
        AND json_extract(type.value,'$.code')=COALESCE(json_extract(config.value,'$.default_sale_type'),'dine_in')
    )
  )`;
  const result = await sql(
    db,
    `UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.sale_types',json(?2)),
    updated_at=CURRENT_TIMESTAMP WHERE id=?1 AND selling_settings_json=?3 AND NOT (${invalidDefault})`,
    businessId,
    json,
    saved.json,
  ).run();
  if (!result.meta.changes) {
    if (
      await sql(
        db,
        `SELECT 1 WHERE ${invalidDefault}`,
        businessId,
        json,
      ).first()
    )
      conflict(
        "Change the default sale type in all affected POS profiles, including pending settings, before disabling it.",
      );
    conflict("Sale types changed. Refresh and retry.");
  }
  const updated = await businessSaleTypes(db, businessId);
  return respond({
    sale_types: updated.types,
    revision: await revision(updated.json),
  });
}
