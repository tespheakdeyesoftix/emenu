import type { Env } from "./index";
import { cachedJson, catalogKey } from "./catalogCache";
import { businessRevenueGroups } from "./posRevenueGroups";

export async function readAdminCategories(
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
    return Response.json(
      await cachedJson(
        env.CATALOG_CACHE,
        await catalogKey("category-editor-options-v1", [business, revision]),
        async () => {
          const [categories, groups, series] = await Promise.all([
            env.DB.prepare(
              `SELECT id,parent_id AS parentId,name,name_km AS nameKm,default_revenue_group AS defaultRevenueGroup,product_code_series_id AS productCodeSeriesId FROM categories WHERE business_id=? ORDER BY sort_order,name,id`,
            )
              .bind(business)
              .all(),
            businessRevenueGroups(env.DB, business),
            env.DB.prepare(
              `SELECT id,name,template,digits FROM document_series WHERE business_id=? AND table_name='products' ORDER BY name,id`,
            )
              .bind(business)
              .all(),
          ]);
          return {
            categories: categories.results,
            revenueGroups: groups.groups,
            productCodeSeries: series.results,
          };
        },
      ),
    );
  }
  const page = Number(params.get("page") || 1),
    size = Number(params.get("page_size") || 20),
    q = (params.get("q") || "").trim(),
    mode = params.get("view") || "list",
    active = params.get("active") || "",
    sort = params.get("sort") || "name",
    direction = params.get("direction") || "asc",
    parent = params.get("parent_id") || "";
  if (
    !Number.isSafeInteger(page) ||
    page < 1 ||
    page > 1000000 ||
    ![20, 50, 100].includes(size)
  )
    return bad("Invalid category page or page size");
  if (
    q.length > 120 ||
    !["list", "tree"].includes(mode) ||
    !["", "0", "1"].includes(active) ||
    !["name", "created", "order"].includes(sort) ||
    !["asc", "desc"].includes(direction) ||
    (parent && !/^[a-zA-Z0-9_-]{1,80}$/.test(parent))
  )
    return bad("Invalid category filters");
  const where = ["c.business_id=?"],
    bindings: unknown[] = [business];
  if (active) {
    where.push("c.is_active=?");
    bindings.push(Number(active));
  }
  if (q) {
    where.push(
      `instr(lower(c.name||' '||COALESCE(c.name_km,'')||' '||COALESCE(c.name_en,'')||' '||COALESCE(c.name_zh,'')),lower(?))>0`,
    );
    bindings.push(q);
  }
  if (params.has("parent_id") || (mode === "tree" && !q)) {
    where.push("c.parent_id IS ?");
    bindings.push(parent || null);
  }
  const scope = where.join(" AND "),
    order = {
      name: "COALESCE(NULLIF(c.name_km,''),c.name) COLLATE NOCASE",
      created: "c.created_at",
      order: "c.sort_order",
    }[sort]!;
  const [total, rows] = await Promise.all([
    cachedJson(
      env.CATALOG_CACHE,
      await catalogKey("category-count-v1", [
        business,
        revision,
        scope,
        bindings,
      ]),
      async () =>
        Number(
          (await env.DB.prepare(
            `SELECT count(*) AS total FROM categories c WHERE ${scope}`,
          )
            .bind(...bindings)
            .first("total")) || 0,
        ),
    ),
    env.DB.prepare(
      `SELECT c.id,c.parent_id AS parentId,c.name,c.name_km AS nameKm,c.name_en AS nameEn,c.name_zh AS nameZh,c.is_active AS isActive,c.sort_order AS sortOrder,c.default_revenue_group AS defaultRevenueGroup,c.product_code_series_id AS productCodeSeriesId,c.image_media_id AS imageMediaId,c.image_url AS imageUrl,m.object_key AS imageObjectKey,c.created_at AS createdAt,
      COALESCE(NULLIF(parent.name_km,''),parent.name,'') AS parentName,
      (SELECT count(*) FROM products p WHERE p.business_id=c.business_id AND p.category_id=c.id) AS productCount,
      (SELECT count(*) FROM categories child WHERE child.business_id=c.business_id AND child.parent_id=c.id) AS childCount
      FROM categories c LEFT JOIN categories parent ON parent.business_id=c.business_id AND parent.id=c.parent_id
      LEFT JOIN media m ON m.business_id=c.business_id AND m.id=c.image_media_id
      WHERE ${scope} ORDER BY ${order} ${direction.toUpperCase()},c.id ASC LIMIT ? OFFSET ?`,
    )
      .bind(...bindings, size, (page - 1) * size)
      .all<Record<string, unknown>>(),
  ]);
  return Response.json({
    categories: rows.results.map(({ imageObjectKey, ...row }) => ({
      ...row,
      imageUrl: imageUrl(imageObjectKey, String(row.imageUrl || "")),
    })),
    total,
    page,
    page_size: size,
    has_more: page * size < total,
  });
}
