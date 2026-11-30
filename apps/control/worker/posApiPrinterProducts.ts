import { bodyOf, invalid, missing, pagination, recordId, respond, sql } from "./posApiCore";

const categoryScope = `WITH RECURSIVE selected_categories(id) AS (
  SELECT id FROM categories WHERE business_id=?1 AND id IN (SELECT value FROM json_each(?2))
  UNION
  SELECT child.id FROM categories child JOIN selected_categories parent ON child.parent_id=parent.id
    WHERE child.business_id=?1
)`;
const targets = `${categoryScope}, target_products(id) AS (
  SELECT id FROM products WHERE business_id=?1 AND (
    category_id IN (SELECT id FROM selected_categories) OR id IN (SELECT value FROM json_each(?3))
  )
)`;

function selectedIds(value: unknown, field: string) {
  if (value === undefined) return [];
  if (!Array.isArray(value) || value.length > 1000) invalid(`Invalid ${field}`);
  return [...new Set(value.map(id => recordId(id,field)))];
}

export async function managePrinterProducts(request: Request, url: URL, db: D1Database, businessId: string, printerId: string) {
  const printer = await sql(db,"SELECT id,printer_type FROM printers WHERE business_id=? AND id=?",businessId,printerId)
    .first<{ id: string; printer_type: string }>();
  if (!printer) missing("Printer");
  if (printer.printer_type === "Receipt Printer") invalid("Choose a kitchen or label printer");
  if (request.method === "GET") {
    const categoryId = url.searchParams.has("category_id") ? recordId(url.searchParams.get("category_id"),"category_id") : null;
    if (categoryId && !await sql(db,"SELECT id FROM categories WHERE business_id=? AND id=?",businessId,categoryId).first())
      missing("Category");
    const query = (url.searchParams.get("query") ?? "").trim();
    if (query.length > 120) invalid("Search must be 120 characters or less");
    const { page, limit, offset } = pagination(url);
    const scope = `${categoryScope} SELECT p.id FROM products p WHERE p.business_id=?1
      AND (?3='' OR instr(lower(p.name),lower(?3))>0 OR instr(lower(COALESCE(p.name_km,'')),lower(?3))>0
        OR instr(lower(COALESCE(p.name_en,'')),lower(?3))>0 OR instr(lower(COALESCE(p.name_zh,'')),lower(?3))>0
        OR instr(lower(COALESCE(p.code,'')),lower(?3))>0)
      AND (?4=1 OR p.category_id IN (SELECT id FROM selected_categories))`;
    const bindings = [businessId,JSON.stringify(categoryId ? [categoryId] : []),query,categoryId ? 0 : 1];
    const [categories, count, products] = await db.batch<Record<string, unknown>>([
      sql(db,`SELECT c.id,c.name,c.parent_id,
        (SELECT COUNT(*) FROM products p WHERE p.business_id=c.business_id AND p.category_id=c.id) AS product_count
        FROM categories c WHERE c.business_id=? ORDER BY c.sort_order,c.name COLLATE NOCASE,c.id`,businessId),
      sql(db,`SELECT COUNT(*) AS total FROM (${scope})`,...bindings),
      sql(db,`SELECT p.id,COALESCE(NULLIF(p.name_km,''),p.name) AS name,p.code,p.category_id,
        c.name AS category_name,EXISTS (SELECT 1 FROM product_printers link
          WHERE link.business_id=p.business_id AND link.product_id=p.id AND link.printer_id=?5) AS assigned
        FROM products p JOIN categories c ON c.business_id=p.business_id AND c.id=p.category_id
        WHERE p.business_id=?1 AND p.id IN (${scope})
        ORDER BY name COLLATE NOCASE,p.id LIMIT ?6 OFFSET ?7`,...bindings,printerId,limit,offset),
    ]);
    const total = Number(count.results[0]?.total ?? 0);
    return respond({ categories:categories.results,
      products:products.results.map(row=>({...row,assigned:Boolean(row.assigned)})),
      page,page_size:limit,total,has_more:offset+products.results.length<total });
  }
  if (request.method !== "POST") return respond({code:"METHOD_NOT_ALLOWED",error:"Method not allowed"},405);
  const body = await bodyOf(request);
  if (body.business_id !== undefined && body.business_id !== businessId) invalid("Use the current business");
  const categoryIds = selectedIds(body.category_ids,"category_ids");
  const productIds = selectedIds(body.product_ids,"product_ids");
  if (!categoryIds.length && !productIds.length) invalid("Select at least one category or product");
  for (const [table,ids] of [["categories",categoryIds],["products",productIds]] as const) {
    if (!ids.length) continue;
    const count = await sql(db,`SELECT COUNT(*) AS count FROM ${table} WHERE business_id=?
      AND id IN (SELECT value FROM json_each(?))`,businessId,JSON.stringify(ids)).first<number>("count");
    if (count !== ids.length) invalid("Choose categories and products from this business");
  }
  const bindings = [businessId,JSON.stringify(categoryIds),JSON.stringify(productIds),printerId];
  const [inserted,updated] = await db.batch([
    sql(db,`${targets} INSERT INTO product_printers(business_id,product_id,printer_id)
      SELECT ?1,id,?4 FROM target_products WHERE 1
      ON CONFLICT(business_id,product_id,printer_id) DO NOTHING`,...bindings),
    sql(db,`${targets} UPDATE products SET allow_send_to_kitchen=CASE WHEN ?4 THEN 1 ELSE allow_send_to_kitchen END,updated_at=CURRENT_TIMESTAMP
      WHERE business_id=?1 AND id IN (SELECT id FROM target_products)`,...bindings.slice(0,3), Number(printer.printer_type === "KOT Printer")),
    sql(db,`${targets} UPDATE businesses SET menu_cache_version=menu_cache_version+1,updated_at=CURRENT_TIMESTAMP
      WHERE id=?1 AND EXISTS (SELECT 1 FROM target_products)`,...bindings.slice(0,3)),
  ]);
  const matched = updated.meta.changes;
  const added = inserted.meta.changes;
  return respond({matched,added,already_assigned:matched-added});
}
