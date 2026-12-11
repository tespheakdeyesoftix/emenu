import type { Env } from "./index";
import { cachedJson, catalogKey } from "./catalogCache";
import { businessRevenueGroups } from "./posRevenueGroups";
import { readDocumentTags } from "./documentTags";
import { assignedProductMenu, assignedProductPrinter, missingProductPhoto, missingProductPrice } from "./productCatalogPredicates";
import { productTypeCodes, type ProductType } from "../../../shared/productTypes";

type Row = Record<string, unknown>;
const sortColumns: Record<string, string> = {
  name: "COALESCE(NULLIF(p.name_km,''),p.name) COLLATE NOCASE",
  code: "p.code COLLATE NOCASE",
  price: "p.price_cents",
  category: "c.name COLLATE NOCASE",
  created: "p.created_at",
  updated: "p.updated_at",
};

export async function readAdminProducts(
  request: Request,
  env: Env,
  business: string,
  revision: number,
  imageUrl: (key: unknown, fallback: string) => string,
) {
  const url = new URL(request.url),
    params = url.searchParams;
  const bad = (error: string) => Response.json({ error }, { status: 400 });
  if (url.pathname.endsWith("/options")) {
    const options = await cachedJson(
      env.CATALOG_CACHE,
      await catalogKey("product-management-options-v2", [business, revision]),
      async () => {
        const [categories, groups, series, menus, printers] = await Promise.all(
          [
            env.DB.prepare(
              `SELECT c.id,c.parent_id AS parentId,c.name,c.name_km AS nameKm,c.name_en AS nameEn,c.name_zh AS nameZh,
          c.is_active AS isActive,c.sort_order AS sortOrder,c.default_revenue_group AS defaultRevenueGroup,
          c.product_code_series_id AS productCodeSeriesId,c.image_media_id AS imageMediaId,c.image_url AS imageUrl,
          (SELECT count(*) FROM products p WHERE p.business_id=c.business_id AND p.category_id=c.id AND p.deleted_at IS NULL) AS productCount
          FROM categories c WHERE c.business_id=? ORDER BY c.sort_order,c.name,c.id`,
            )
              .bind(business)
              .all<Row>(),
            businessRevenueGroups(env.DB, business),
            env.DB.prepare(
              "SELECT id,name,template,digits FROM document_series WHERE business_id=? AND table_name='products' ORDER BY name,id",
            )
              .bind(business)
              .all(),
            env.DB.prepare(
              `SELECT id,parent_id AS parentId,COALESCE(NULLIF(name_km,''),NULLIF(name_en,''),name_zh,slug) AS name
            FROM menus WHERE business_id=? AND deleted_in_admin=0 ORDER BY sort_order,name,id`,
            )
              .bind(business)
              .all(),
            env.DB.prepare(
              `SELECT id,printer_name AS name,printer_type AS type FROM printers
            WHERE business_id=? AND printer_type IN ('KOT Printer','Label Printer') ORDER BY printer_name,id`,
            )
              .bind(business)
              .all(),
          ],
        );
        return {
          categories: categories.results,
          revenueGroups: groups.groups,
          productCodeSeries: series.results,
          menus: menus.results,
          printers: printers.results,
        };
      },
    );
    return Response.json(options);
  }
  const page = Number(params.get("page") || 1),
    pageSize = Number(params.get("page_size") || 20);
  if (
    !Number.isSafeInteger(page) ||
    page < 1 ||
    page > 1_000_000 ||
    !Number.isSafeInteger(pageSize) ||
    pageSize < 1 ||
    pageSize > 100
  )
    return bad("Invalid product page or page size");
  const q = (params.get("q") || "").trim();
  if (q.length > 120) return bad("Search must be at most 120 characters");
  const sort = params.get("sort") || "name",
    direction = params.get("direction") || "asc";
  if (!Object.hasOwn(sortColumns, sort) || !["asc", "desc"].includes(direction))
    return bad("Invalid product sort");
  const filters = ["p.business_id=?", "p.deleted_at IS NULL"],
    values: unknown[] = [business];
  const productType = params.get("product_type") || "";
  if (productType) {
    if (!productTypeCodes.includes(productType as ProductType)) return bad("Invalid product type filter");
    filters.push("p.product_type=?");
    values.push(productType);
  }
  for (const [param, column] of [
    ["active", "is_active"],
    ["allow_sale", "allow_sale"],
    ["published", "is_available"],
    ["featured", "is_featured"],
  ]) {
    const value = params.get(param);
    if (!value) continue;
    if (!["0", "1"].includes(value)) return bad("Invalid " + param + " filter");
    filters.push(`p.${column}=?`);
    values.push(Number(value));
  }
  const missingPredicates: Record<string, string> = {
    missing_photo: missingProductPhoto,
    missing_price: missingProductPrice,
  };
  for (const [param, predicate] of Object.entries(missingPredicates)) {
    const value = params.get(param);
    if (!value) continue;
    if (!["0", "1"].includes(value)) return bad("Invalid " + param + " filter");
    filters.push(`${value === "0" ? "NOT " : ""}(${predicate})`);
  }
  const category = params.get("category_id") || "",
    revenue = params.get("revenue_group") || "",
    menu = params.get("menu_id") || "",
    printer = params.get("printer_id") || "";
  for (const id of [category, revenue, menu, printer])
    if (id && !/^[a-zA-Z0-9_-]{1,80}$/.test(id))
      return bad("Invalid product filter ID");
  let cte = "";
  const scopeBindings: unknown[] = [];
  if (category) {
    cte = `WITH RECURSIVE selected_categories(id) AS (SELECT id FROM categories WHERE business_id=? AND id=?
      UNION SELECT c.id FROM categories c JOIN selected_categories parent ON c.parent_id=parent.id WHERE c.business_id=?)`;
    filters.push("p.category_id IN (SELECT id FROM selected_categories)");
    scopeBindings.push(business, category, business);
  }
  if (menu) {
    cte += `${cte ? "," : "WITH RECURSIVE"} selected_menus(id) AS (
      SELECT id FROM menus WHERE business_id=? AND id=? AND deleted_in_admin=0
      UNION SELECT child.id FROM menus child JOIN selected_menus parent ON child.parent_id=parent.id
      WHERE child.business_id=? AND child.deleted_in_admin=0)`;
    scopeBindings.push(business, menu, business);
    filters.push(`EXISTS (SELECT 1 FROM menu_products mp WHERE mp.business_id=p.business_id AND mp.product_id=p.id
      AND mp.menu_id IN (SELECT id FROM selected_menus)
      AND NOT EXISTS (SELECT 1 FROM menu_product_exclusions x WHERE x.business_id=mp.business_id
        AND x.product_id=mp.product_id AND x.menu_id=mp.menu_id))`);
  }
  const printerAssignment = params.get("printer_assignment") || "";
  if (
    printerAssignment &&
    !["assigned", "unassigned"].includes(printerAssignment)
  )
    return bad("Invalid printer assignment filter");
  const assignedPrinter = assignedProductPrinter;
  const menuAssignment = params.get("menu_assignment") || "";
  if (menuAssignment && !["assigned", "unassigned"].includes(menuAssignment)) return bad("Invalid menu assignment filter");
  if (menuAssignment) filters.push(`${menuAssignment === "unassigned" ? "NOT " : ""}EXISTS (${assignedProductMenu})`);
  if (printer) {
    filters.push(`EXISTS (${assignedPrinter} AND pp.printer_id=?)`);
    values.push(printer);
  }
  if (printerAssignment)
    filters.push(
      `${printerAssignment === "unassigned" ? "NOT " : ""}EXISTS (${assignedPrinter})`,
    );
  if (revenue) {
    filters.push("p.revenue_group=?");
    values.push(revenue);
  }
  if (q) {
    filters.push(
      `(instr(lower(COALESCE(p.code,'')||' '||p.name||' '||COALESCE(p.name_km,'')||' '||COALESCE(p.name_en,'')||' '||COALESCE(p.name_zh,'')),lower(?))>0)`,
    );
    values.push(q);
  }
  const tagIds = [...new Set(params.getAll("tag_id"))];
  if (
    tagIds.length > 20 ||
    tagIds.some((id) => !/^[a-zA-Z0-9_-]{1,80}$/.test(id))
  )
    return bad("Invalid product tags");
  if (tagIds.length) {
    filters.push(`EXISTS (SELECT 1 FROM document_tags dt WHERE dt.business_id=p.business_id AND dt.table_name='products'
      AND dt.document_id=p.id AND dt.tag_id IN (SELECT value FROM json_each(?)))`);
    values.push(JSON.stringify(tagIds));
  }
  const bindings = [...scopeBindings, ...values],
    where = filters.join(" AND ");
  const loadCount = async () =>
    Number(
      (await env.DB.prepare(
        `${cte} SELECT count(*) AS total FROM products p WHERE ${where}`,
      )
        .bind(...bindings)
        .first("total")) ?? 0,
    );
  const [total, rows] = await Promise.all([
    tagIds.length
      ? loadCount()
      : cachedJson(
          env.CATALOG_CACHE,
          await catalogKey("product-management-count-v1", [
            business,
            revision,
            where,
            bindings,
          ]),
          loadCount,
        ),
    env.DB.prepare(
      `${cte} SELECT p.id,p.code,COALESCE(NULLIF(p.name_km,''),p.name) AS name,p.name_km AS nameKm,p.name_en AS nameEn,p.name_zh AS nameZh,
      p.category_id AS categoryId,COALESCE(NULLIF(c.name_km,''),c.name) AS categoryName,p.revenue_group AS revenueGroup,p.unit,p.price_cents AS priceCents,
      p.is_active AS isActive,p.allow_sale AS allowSale,p.is_available AS isAvailable,p.is_featured AS isFeatured,
      p.product_type AS productType,p.service_duration_min AS serviceDurationMin,
      p.require_select_employee AS requireSelectEmployee,p.image_url AS imageUrl,m.object_key AS imageObjectKey,
      p.created_at AS createdAt,p.updated_at AS updatedAt FROM products p
      LEFT JOIN categories c ON c.id=p.category_id AND c.business_id=p.business_id
      LEFT JOIN media m ON m.id=p.primary_media_id AND m.business_id=p.business_id
      WHERE ${where} ORDER BY ${sortColumns[sort]} ${direction.toUpperCase()},p.id ASC LIMIT ? OFFSET ?`,
    )
      .bind(...bindings, pageSize, (page - 1) * pageSize)
      .all<Row>(),
  ]);
  const tags = await readDocumentTags(
    env.DB,
    business,
    "products",
    rows.results.map((row) => String(row.id)),
  );
  return Response.json({
    page,
    page_size: pageSize,
    total,
    has_more: page * pageSize < total,
    products: rows.results.map(({ imageObjectKey, ...row }) => ({
      ...row,
      imageUrl: imageUrl(imageObjectKey, String(row.imageUrl || "")),
      tags: tags.byDocument.get(String(row.id)) || [],
    })),
  });
}
