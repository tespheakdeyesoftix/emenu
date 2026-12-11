import type { Env } from "./index";
import type {
  ManagedPriceOptions,
  ManagedPricePage,
  ManagedPriceProduct,
  ManagedPriceEntry,
} from "../../../shared/manageProductPrices";
import { cachedJson, catalogKey } from "./catalogCache";

export async function readManagedProductPrices(
  request: Request,
  env: Env,
  business: string,
  revision: number,
) {
  const url = new URL(request.url),
    params = url.searchParams;
  if (url.pathname.endsWith("/options")) {
    const result = await cachedJson<ManagedPriceOptions>(
      env.CATALOG_CACHE,
      await catalogKey("managed-price-options-v1", [business, revision]),
      async () => {
        const [categories, lists] = await env.DB.batch<Record<string, unknown>>(
          [
            env.DB.prepare(
              `SELECT id,parent_id AS parentId,COALESCE(NULLIF(name_km,''),name) AS name FROM categories WHERE business_id=? ORDER BY sort_order,name,id`,
            ).bind(business),
            env.DB.prepare(
              `SELECT id,name,is_normal AS isNormal FROM price_lists WHERE business_id=? AND is_archived=0 ORDER BY is_normal DESC,created_at,id`,
            ).bind(business),
          ],
        );
        return {
          categories: categories.results as ManagedPriceOptions["categories"],
          priceLists: lists.results as ManagedPriceOptions["priceLists"],
        };
      },
    );
    return Response.json(result, {
      headers: { "cache-control": "private, no-store" },
    });
  }
  const page = Number(params.get("page") || 1),
    pageSize = Number(params.get("page_size") || 20);
  const search = (params.get("q") || "").trim(),
    category = params.get("category_id") || "";
  const bad = () =>
    Response.json({ error: "Invalid price page or filter" }, { status: 400 });
  if (
    !Number.isSafeInteger(page) ||
    page < 1 ||
    page > 1_000_000 ||
    ![20, 50, 100].includes(pageSize) ||
    search.length > 120 ||
    (category && !/^[a-zA-Z0-9_-]{1,80}$/.test(category))
  )
    return bad();
  let cte = "";
  const bindings: unknown[] = [];
  if (category) {
    cte = `WITH RECURSIVE selected_categories(id) AS (SELECT id FROM categories WHERE business_id=? AND id=?
      UNION SELECT child.id FROM categories child JOIN selected_categories parent ON child.parent_id=parent.id WHERE child.business_id=?)`;
    bindings.push(business, category, business);
  }
  const filters = ["p.business_id=?", "p.deleted_at IS NULL"];
  bindings.push(business);
  if (category)
    filters.push("p.category_id IN (SELECT id FROM selected_categories)");
  if (search) {
    filters.push(
      `instr(lower(COALESCE(p.code,'')||' '||p.name||' '||COALESCE(p.name_km,'')||' '||COALESCE(p.name_en,'')||' '||COALESCE(p.name_zh,'')),lower(?))>0`,
    );
    bindings.push(search);
  }
  const where = filters.join(" AND ");
  const result = await cachedJson<ManagedPricePage>(
    env.CATALOG_CACHE,
    await catalogKey("managed-price-page-v1", [
      business,
      revision,
      page,
      pageSize,
      search,
      category,
    ]),
    async () => {
      const total = await cachedJson<number>(
        env.CATALOG_CACHE,
        await catalogKey("managed-price-count-v1", [
          business,
          revision,
          search,
          category,
        ]),
        async () =>
          Number(
            (await env.DB.prepare(
              `${cte} SELECT COUNT(*) AS total FROM products p WHERE ${where}`,
            )
              .bind(...bindings)
              .first("total")) || 0,
          ),
      );
      const current = Math.min(page, Math.max(1, Math.ceil(total / pageSize)));
      const products = await env.DB.prepare(
        `${cte} SELECT p.id,p.code,COALESCE(NULLIF(p.name_km,''),p.name) AS name,
      p.category_id AS categoryId,p.price_cents AS priceCents,p.portions_json AS portionsJson
      FROM products p WHERE ${where} ORDER BY COALESCE(NULLIF(p.name_km,''),p.name) COLLATE NOCASE,p.id LIMIT ? OFFSET ?`,
      )
        .bind(...bindings, pageSize, (current - 1) * pageSize)
        .all<Record<string, unknown>>();
      const ids = products.results.map((product) => String(product.id));
      const prices = ids.length
        ? (
            await env.DB.prepare(
              `SELECT pp.product_id AS productId,pp.price_list_id AS priceListId,
      CASE WHEN pp.target_key='base' THEN NULL ELSE pp.target_key END AS portionId,pp.price_amount AS priceCents
      FROM product_prices pp JOIN price_lists pl ON pl.business_id=pp.business_id AND pl.id=pp.price_list_id
      WHERE pp.business_id=? AND pp.product_id IN (SELECT value FROM json_each(?)) AND pl.is_archived=0`,
            )
              .bind(business, JSON.stringify(ids))
              .all<ManagedPriceEntry>()
          ).results
        : [];
      return {
        page: current,
        pageSize,
        total,
        hasMore: current * pageSize < total,
        priceEntries: prices,
        products: products.results.map(({ portionsJson, ...product }) => ({
          ...product,
          portions: JSON.parse(String(portionsJson || "[]")),
        })) as ManagedPriceProduct[],
      };
    },
  );
  return Response.json(result, {
    headers: { "cache-control": "private, no-store" },
  });
}
