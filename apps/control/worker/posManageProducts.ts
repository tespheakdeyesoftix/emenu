import type { Env } from "./index";
import { inheritedCategoryDefaults } from "../../../shared/categoryDefaults";
import { categoryDefaults } from "./categoryDefaults";
import { priceMinor } from "./posApiCatalog";
import { businessRevenueGroups } from "./posRevenueGroups";
import {
  Command, PosError, integer, invalid, pageOf, recordId, requireManager, respond, sql, type PosContext,
} from "./posApiCore";

type Fields = Record<string, unknown>;
type Category = Fields & {
  id: string; parent_id: string | null; is_active: number;
  default_revenue_group: string | null; product_code_series_id: string | null;
};

export type CatalogManagement = {
  enabled(db: D1Database, businessId: string): Promise<boolean>;
  create(env: Env, businessId: string, body: Fields, menusDisabled: boolean,
    commit: (writes: D1PreparedStatement[], result: Fields) => Promise<Response>): Promise<Response>;
  upload(request: Request, env: Env, businessId: string): Promise<Response>;
};

export async function manageProducts(request: Request, env: Env, context: PosContext,
  path: string, readOnly: boolean, catalog: CatalogManagement) {
  const { db, identity } = context;
  const { business_id: business, currency } = identity;
  requireManager(identity.role);
  if (!await catalog.enabled(db, business))
    throw new PosError(403, "CONTROL_PAGE_DISABLED", "The product catalog is disabled for this business.");
  if (request.method === "GET" && path === "/manage/categories") {
    const categories = await sql(db, `SELECT id,parent_id,name,name_en,name_km,is_active,
      default_revenue_group,product_code_series_id FROM categories
      WHERE business_id=? ORDER BY name COLLATE NOCASE,id`, business).all<Category>();
    const defaults = categories.results.map(row => ({
      id: row.id, parentId: row.parent_id, defaultRevenueGroup: row.default_revenue_group,
      productCodeSeriesId: row.product_code_series_id,
    }));
    return respond({ categories: categories.results.filter(row => row.is_active === 1)
      .map(({ is_active, ...row }) => ({
        ...row, effective_product_code_series_id: inheritedCategoryDefaults(defaults, row.id).productCodeSeriesId,
      })) });
  }
  if (request.method === "GET" && path === "/manage/products") {
    const url = new URL(request.url);
    if (!url.searchParams.has("page_size")) url.searchParams.set("page_size", "20");
    const language = url.searchParams.get("language");
    if (language !== null && language !== "en" && language !== "km") invalid("Invalid product language");
    const label = (table: string) => language
      ? `COALESCE(NULLIF(trim(${table}.name_${language}),''),NULLIF(trim(${table}.name),''),${table}.id)`
      : `${table}.name`;
    const name = label("p"), categoryName = label("c");
    const order: Record<string, string> = {
      name: `${name} COLLATE NOCASE,p.id`,
      name_desc: `${name} COLLATE NOCASE DESC,p.id`,
      newest: "p.created_at DESC,p.id",
      price_asc: `p.price_cents,${name} COLLATE NOCASE,p.id`,
      price_desc: `p.price_cents DESC,${name} COLLATE NOCASE,p.id`,
      category: `${categoryName} COLLATE NOCASE,c.id,${name} COLLATE NOCASE,p.id`,
      code: `p.code COLLATE NOCASE,${name} COLLATE NOCASE,p.id`,
    };
    const sort = url.searchParams.get("sort") ?? "name";
    if (!Object.hasOwn(order, sort)) invalid("Invalid product sort");
    const term = url.searchParams.get("q")?.trim() ?? "";
    const filters = ["p.business_id=?"];
    const params: unknown[] = [business];
    if (term) {
      filters.push(`(instr(lower(p.code),lower(?))>0 OR instr(lower(p.name),lower(?))>0
        OR instr(lower(p.name_en),lower(?))>0 OR instr(lower(p.name_km),lower(?))>0)`);
      params.push(term, term, term, term);
    }
    for (const key of ["category_id", "revenue_group"]) {
      const value = url.searchParams.get(key);
      if (value !== null) {
        filters.push(`p.${key}=?`);
        params.push(recordId(value, key));
      }
    }
    for (const key of ["is_available", "is_featured", "is_open_product", "allow_send_to_kitchen"]) {
      const value = url.searchParams.get(key);
      if (value !== null) {
        if (value !== "0" && value !== "1") invalid(`Invalid ${key} filter`);
        filters.push(`p.${key}=?`);
        params.push(Number(value));
      }
    }
    const page = await pageOf(db, url, "products", `SELECT p.id,p.code,p.name,p.name_km,
      p.name_en,p.price_cents,p.image_url,p.category_id,p.revenue_group,p.is_available,
      p.is_featured,p.is_open_product,p.allow_send_to_kitchen,${categoryName} AS category_name
      FROM products p JOIN categories c ON c.business_id=p.business_id AND c.id=p.category_id
      WHERE ${filters.join(" AND ")} ORDER BY ${order[sort]}`, params);
    // Include inactive categories/groups too: managers must be able to find products that still use them.
    const options = page.page === 1 ? {
      categories: (await sql(db, `SELECT id,parent_id,name,name_en,name_km,is_active FROM categories
        WHERE business_id=? ORDER BY name COLLATE NOCASE,id`, business).all()).results,
      revenue_groups: (await businessRevenueGroups(db, business)).groups,
    } : undefined;
    return respond({ ...page, currency, ...(options && { filter_options: options }),
      products: (page.products as Fields[]).map(({ price_cents, ...row }) => ({
        ...row, price_minor: priceMinor(Number(price_cents), currency),
        is_available: Boolean(row.is_available), is_featured: Boolean(row.is_featured),
        is_open_product: Boolean(row.is_open_product), allow_send_to_kitchen: Boolean(row.allow_send_to_kitchen),
      })) });
  }
  if (request.method !== "POST" || path === "/manage/categories")
    throw new PosError(405, "METHOD_NOT_ALLOWED", "Unsupported catalog operation.");
  if (readOnly) throw new PosError(402, "READ_ONLY", "The subscription is read only.");
  if (path === "/manage/products/photo") return catalog.upload(request, env, business);

  const command = await Command.read(request, context);
  if (command instanceof Response) return command;
  const { name, code, category_id, media_id, price_minor } = command.body;
  if (typeof name !== "string" || !name.trim() || name.trim().length > 250) invalid("Enter a product name (up to 250 characters).");
  if (code != null && (typeof code !== "string" || code.trim().length > 64)) invalid("Enter a product code (up to 64 characters).");
  const productCode = typeof code === "string" ? code.trim() : "";
  if (typeof category_id !== "string" || !category_id) invalid("Select a category.");
  if (media_id != null && typeof media_id !== "string") invalid("Invalid photo.");
  if (command.body.currency !== currency) invalid("The business currency has changed. Reopen the product form.");
  const price = integer(price_minor, "selling price", 0);
  const category = await sql(db, "SELECT id FROM categories WHERE id=? AND business_id=? AND is_active=1",
    category_id, business).first<{ id: string }>();
  if (!category) throw new PosError(404, "CATEGORY_NOT_FOUND", "Choose an active category from this business.");
  const defaults = await categoryDefaults(db, business, category_id);
  if (!productCode && !defaults.productCodeSeriesId)
    invalid("Enter a product code or configure a product code series for this category.");
  return catalog.create(env, business, {
    nameKm: name.trim(), code: productCode || null, categoryId: category_id,
    revenueGroup: defaults.revenueGroup ?? "general",
    priceCents: price / (currency === "USD" ? 100 : 1),
    ...(media_id && { mediaIds: [media_id], primaryMediaId: media_id }),
  }, false, (writes, result) => command.commit(201, {
    manager: true, allowStoreAuthority: true,
    query: "EXISTS (SELECT 1 FROM categories WHERE business_id=? AND id=? AND is_active=1)",
    params: [business, category_id],
  }, writes, {
    query: "SELECT json_object('id',id,'code',code,'revenueGroup',revenue_group) FROM products WHERE id=? AND business_id=?",
    params: [result.id, business],
  }));
}
