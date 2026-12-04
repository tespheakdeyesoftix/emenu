import type { Env } from "./index";
import type { CatalogManagement } from "./posManageProducts";
import { categoryProductSeries } from "./categoryDefaults";
import { businessRevenueGroups, categoryDefaultRevenueGroup } from "./posRevenueGroups";
import {
  Command, PosError, boolean, conflict, digest, integer, invalid, missing, newId,
  recordId, requireManager, respond, sql, type PosContext,
} from "./posApiCore";

type Category = {
  id: string;
  parent_id: string | null;
  name: string;
  name_km: string | null;
  name_en: string | null;
  name_zh: string | null;
  image_url: string | null;
  image_media_id: string | null;
  sort_order: number;
  is_active: number;
  default_revenue_group: string | null;
  product_code_series_id: string | null;
  state: string;
};

const fields = [
  "id", "parent_id", "name", "name_km", "name_en", "name_zh", "image_url",
  "image_media_id", "sort_order", "is_active", "default_revenue_group",
  "product_code_series_id",
];
const state = "json_array(" + fields.join(",") + ")";
const select = "SELECT " + fields.join(",") + "," + state + " AS state FROM categories WHERE business_id=?";
const unreferenced = `NOT EXISTS (SELECT 1 FROM products WHERE business_id=? AND category_id=?)
  AND NOT EXISTS (SELECT 1 FROM categories WHERE business_id=? AND parent_id=?)`;

function textField(value: unknown, required = false) {
  if (value == null && !required) return null;
  if (typeof value !== "string" || value.trim().length > 250 || (required && !value.trim())) {
    invalid("Enter a category name of up to 250 characters");
  }
  return value.trim() || null;
}

export async function manageCategories(
  request: Request, env: Env, ctx: PosContext, id: string | undefined,
  readOnly: boolean, catalog: CatalogManagement,
) {
  const { db, identity: { business_id: business, role } } = ctx;
  requireManager(role);
  if (!await catalog.enabled(db, business)) {
    throw new PosError(403, "CONTROL_PAGE_DISABLED", "The product catalog is disabled for this business.");
  }
  if (request.method === "GET" && !id) {
    const [categories, series, revenue] = await Promise.all([
      sql(db, select + " ORDER BY sort_order,name COLLATE NOCASE,id", business).all<Category>(),
      sql(db, "SELECT id,name FROM document_series WHERE business_id=? AND table_name='products' ORDER BY name,id", business).all(),
      businessRevenueGroups(db, business),
    ]);
    return respond({
      category_management: true,
      read_only: readOnly,
      categories: await Promise.all(categories.results.map(async ({ state, ...row }) => ({
        ...row, revision: await digest(state),
      }))),
      product_code_series: series.results,
      revenue_groups: revenue.groups,
    });
  }
  const creating = !id && request.method === "POST";
  const deleting = id && request.method === "DELETE";
  if (!creating && !deleting && !(id && request.method === "PATCH")) {
    throw new PosError(405, "METHOD_NOT_ALLOWED", "Unsupported category operation.");
  }
  if (readOnly) throw new PosError(402, "READ_ONLY", "The subscription is read only.");
  const command = await Command.read(request, ctx);
  if (command instanceof Response) return command;
  const existing = id ? await sql(db, select + " AND id=?", business, id).first<Category>() : null;
  if (id && !existing) missing("Category");
  if (existing && command.body.revision !== await digest(existing.state)) {
    conflict("This category changed. Reload it before saving.", "CATEGORY_CHANGED");
  }
  const categoryId = id ?? newId("cat");
  const guards = ["1"];
  const params: unknown[] = [];
  if (existing) {
    guards.push("EXISTS (SELECT 1 FROM categories WHERE business_id=? AND id=? AND " + state + "=?)");
    params.push(business, categoryId, existing.state);
  }
  const version = catalog.edit.publicMenuVersionStatement(db, business);
  const result = { query: "SELECT json_object('id',?)", params: [categoryId] };
  if (deleting) {
    const dependencies = [business, categoryId, business, categoryId];
    const canDelete = () => sql(db, "SELECT " + unreferenced + " AS empty", ...dependencies).first<number>("empty");
    const reject = () => conflict("Move this category's products and subcategories before deleting it.", "CATEGORY_IN_USE");
    if (!await canDelete()) reject();
    guards.push(unreferenced);
    params.push(...dependencies);
    try {
      return await command.commit(200, { manager: true, allowStoreAuthority: true, query: guards.join(" AND "), params }, [
        sql(db, "DELETE FROM categories WHERE business_id=? AND id=?", business, categoryId), version,
      ], result);
    } catch (error) {
      if (String(error).includes("POS_STATE_CONFLICT") && !await canDelete()) reject();
      throw error;
    }
  }

  const body = command.body;
  const name = textField(body.name_km, true);
  const nameEn = textField(body.name_en);
  const nameZh = textField(body.name_zh);
  const parent = body.parent_id == null ? null : recordId(body.parent_id, "parent category");
  const order = integer(body.sort_order, "sort order", 0);
  const active = Number(boolean(body.is_active, "active"));
  const series = await categoryProductSeries(db, business, body.product_code_series_id, existing?.product_code_series_id);
  const revenue = await categoryDefaultRevenueGroup(db, business, body.default_revenue_group, existing?.default_revenue_group);
  if (parent !== null) {
    const parentGuard = `(WITH RECURSIVE ancestors(id,parent_id) AS (
      SELECT id,parent_id FROM categories WHERE business_id=? AND id=?
      UNION SELECT c.id,c.parent_id FROM categories c JOIN ancestors a ON c.id=a.parent_id WHERE c.business_id=?
    ) SELECT EXISTS(SELECT 1 FROM ancestors) AND NOT EXISTS(SELECT 1 FROM ancestors WHERE id=?))`;
    const parentParams = [business, parent, business, categoryId];
    if (!await sql(db, "SELECT " + parentGuard + " AS valid", ...parentParams).first<number>("valid")) {
      invalid("Choose an existing parent outside this category's descendants");
    }
    guards.push(parentGuard);
    params.push(...parentParams);
  }
  if (series !== null) {
    guards.push("EXISTS(SELECT 1 FROM document_series WHERE business_id=? AND id=? AND table_name='products')");
    params.push(business, series);
  }
  let photoId = existing?.image_media_id ?? null;
  let photoUrl = existing?.image_url ?? null;
  if (body.media_id !== undefined) {
    photoId = body.media_id === null ? null : recordId(body.media_id, "category photo");
    photoUrl = null;
    if (photoId !== null) {
      const photo = await sql(db, "SELECT object_key FROM media WHERE business_id=? AND id=?", business, photoId)
        .first<{ object_key: string }>();
      if (!photo) missing("Category photo");
      photoUrl = catalog.edit.mediaUrl(env, photo.object_key, env.PUBLIC_ASSET_BASE.replace(/\/$/, "") + "/" + photoId);
      guards.push("EXISTS(SELECT 1 FROM media WHERE business_id=? AND id=?)");
      params.push(business, photoId);
    }
  }
  const values = [parent, name, name, nameEn, nameZh, order, active, revenue, series, photoId, photoUrl];
  const write = creating
    ? sql(db, `INSERT INTO categories(id,business_id,slug,parent_id,name,name_km,name_en,name_zh,sort_order,is_active,
       default_revenue_group,product_code_series_id,image_media_id,image_url) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
      categoryId, business, categoryId, ...values)
    : sql(db, `UPDATE categories SET parent_id=?,name=?,name_km=?,name_en=?,name_zh=?,sort_order=?,is_active=?,
       default_revenue_group=?,product_code_series_id=?,image_media_id=?,image_url=? WHERE business_id=? AND id=?`,
      ...values, business, categoryId);
  return command.commit(creating ? 201 : 200, {
    manager: true, allowStoreAuthority: true, query: guards.join(" AND "), params,
  }, [write, version], result);
}
