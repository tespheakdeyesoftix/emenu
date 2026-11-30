import type { DeliveryCompany } from "../../../shared/deliveryCompanies";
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
  type ProfileConfig,
} from "./posApiCore";

export async function businessDeliveryCompanies(
  db: D1Database,
  businessId: string,
  origin = "",
) {
  const json = await sql(
    db,
    "SELECT selling_settings_json FROM businesses WHERE id=?",
    businessId,
  ).first<string>("selling_settings_json");
  if (json == null) missing("Business");
  const rows: DeliveryCompany[] = JSON.parse(json).delivery_companies ?? [];
  return {
    json,
    rows,
    companies: rows.map((company) => ({
      ...company,
      logo_url: company.logo_media_id
        ? origin + "/media/" + encodeURIComponent(company.logo_media_id)
        : null,
    })),
  };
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
export function unavailableDefaultDeliveryCompany(
  config: string,
  business: string,
) {
  return `${config} IS NOT NULL AND json_extract(${config},'$.default_delivery_company') IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM businesses b,json_each(b.selling_settings_json,'$.delivery_companies') company
    WHERE b.id=${business} AND json_extract(company.value,'$.enabled')=1
      AND json_extract(company.value,'$.id')=json_extract(${config},'$.default_delivery_company'))`;
}
export async function readDefaultDeliveryCompany(
  db: D1Database,
  businessId: string,
  input: Record<string, unknown>,
  saved?: ProfileConfig,
) {
  const value =
    input.default_delivery_company === undefined
      ? saved?.default_delivery_company
      : input.default_delivery_company;
  if (value == null || value === "") return null;
  const id = recordId(value, "default_delivery_company"),
    { rows } = await businessDeliveryCompanies(db, businessId);
  if (!rows.some((company) => company.id === id && company.enabled))
    invalid("Choose an enabled delivery company from this business");
  return id;
}
export async function chooseDeliveryCompany(
  db: D1Database,
  businessId: string,
  saleType: string,
  value: unknown,
  fallback?: string | null,
  existing?: string | null,
  offline = false,
) {
  if (saleType !== "delivery") return null;
  const selected = value === undefined ? (existing ?? fallback) : value;
  if (selected == null || selected === "")
    invalid("Choose a delivery company for Delivery sales");
  const id = recordId(selected, "delivery_company"),
    { rows } = await businessDeliveryCompanies(db, businessId);
  if (
    !rows.some(
      (company) =>
        company.id === id && (company.enabled || id === existing || offline),
    )
  )
    invalid("Choose an enabled delivery company from this business");
  return id;
}
export const deliveryCompanyNameSql = (
  sale = "s",
) => `(SELECT json_extract(company.value,'$.name')
  FROM businesses b,json_each(b.selling_settings_json,'$.delivery_companies') company
  WHERE b.id=${sale}.business_id AND json_extract(company.value,'$.id')=${sale}.delivery_company)`;

export async function manageDeliveryCompanies(
  request: Request,
  db: D1Database,
  businessId: string,
  id?: string,
) {
  const saved = await businessDeliveryCompanies(
      db,
      businessId,
      new URL(request.url).origin,
    ),
    current = id ? saved.rows.find((row) => row.id === id) : null;
  if (id && !current) missing("Delivery company");
  const response = async () => {
    const next = await businessDeliveryCompanies(
      db,
      businessId,
      new URL(request.url).origin,
    );
    return {
      delivery_companies: next.companies,
      revision: await revision(next.json),
    };
  };
  if (request.method === "GET")
    return respond(
      id
        ? {
            delivery_company: saved.companies.find((row) => row.id === id),
            revision: await revision(saved.json),
          }
        : await response(),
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
    conflict("Delivery companies changed. Refresh and retry.");
  let company: DeliveryCompany | undefined;
  if (request.method !== "DELETE") {
    const logo =
      body.logo_media_id === undefined
        ? (current?.logo_media_id ?? null)
        : body.logo_media_id;
    const logoId =
      logo == null || logo === "" ? null : recordId(logo, "logo_media_id");
    if (
      logoId &&
      !(await sql(
        db,
        "SELECT 1 FROM media WHERE business_id=? AND id=? AND content_type IN ('image/jpeg','image/png','image/webp')",
        businessId,
        logoId,
      ).first())
    )
      invalid("Choose an uploaded logo from this business");
    company = {
      id: id ?? newId("dc"),
      name: string(body.name ?? current?.name, "company name", 120),
      logo_media_id: logoId,
      enabled: boolean(body.enabled ?? current?.enabled ?? true, "enabled"),
    };
    if (
      saved.rows.some(
        (row) =>
          row.id !== id &&
          row.name.toLowerCase() === company!.name.toLowerCase(),
      )
    )
      invalid("A delivery company with this name already exists");
    if (!id && saved.rows.length >= 200)
      invalid("A business can have up to 200 delivery companies");
  }
  const profileReference = `EXISTS (SELECT 1 FROM pos_profiles p,json_each(json_array(p.config_json,p.pending_config_json)) config
    WHERE p.business_id=?1 AND json_extract(config.value,'$.default_delivery_company')=?4)`;
  const saleReference =
    "EXISTS(SELECT 1 FROM sales WHERE business_id=?1 AND delivery_company=?4)";
  const removing = request.method === "DELETE",
    disabling = company?.enabled === false;
  const guard = removing
    ? ` AND NOT (${profileReference}) AND NOT (${saleReference})`
    : disabling
      ? ` AND NOT (${profileReference})`
      : "";
  const rows = removing
    ? saved.rows.filter((row) => row.id !== id)
    : current
      ? saved.rows.map((row) => (row.id === id ? company! : row))
      : [...saved.rows, company!];
  const result = await sql(
    db,
    `UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.delivery_companies',json(?2)),updated_at=CURRENT_TIMESTAMP
    WHERE id=?1 AND selling_settings_json=?3${guard}`,
    businessId,
    JSON.stringify(rows),
    saved.json,
    ...(guard ? [id ?? null] : []),
  ).run();
  if (!result.meta.changes) {
    if (
      (removing || disabling) &&
      (await sql(
        db,
        `SELECT 1 WHERE ${profileReference}`,
        businessId,
        null,
        null,
        id,
      ).first())
    )
      conflict(
        "Change the default delivery company in all affected POS profiles, including pending settings, first.",
      );
    if (
      removing &&
      (await sql(
        db,
        `SELECT 1 WHERE ${saleReference}`,
        businessId,
        null,
        null,
        id,
      ).first())
    )
      conflict(
        "This company is used by sales. Disable it instead of deleting it.",
      );
    conflict("Delivery companies changed. Refresh and retry.");
  }
  const updated = await response();
  return respond(
    {
      ...updated,
      ...(removing
        ? { deleted: true }
        : {
            delivery_company: updated.delivery_companies.find(
              (row) => row.id === company!.id,
            ),
          }),
    },
    id ? 200 : 201,
  );
}
