import type { Env } from "./index";
import type {
  ProductOverview,
  ProductOverviewCounts,
} from "../../../shared/productOverview";
import { cachedJson, catalogKey } from "./catalogCache";
import { businessRevenueGroups } from "./posRevenueGroups";
import {
  assignedProductMenu,
  assignedProductPrinter,
  missingProductPhoto,
  missingProductPrice,
} from "./productCatalogPredicates";
type CachedOverview = Omit<ProductOverview, "recent"> & {
  recent: (ProductOverview["recent"][number] & { imageObjectKey: unknown })[];
};

export async function readProductOverview(
  env: Env,
  business: string,
  revision: number,
  imageUrl: (key: unknown, fallback: string) => string,
) {
  const data = await cachedJson<CachedOverview>(
    env.CATALOG_CACHE,
    await catalogKey("product-overview-v1", [business, revision]),
    async () => {
      const sum = (predicate: string, key: string) =>
        `COALESCE(SUM(CASE WHEN ${predicate} THEN 1 ELSE 0 END),0) AS ${key}`;
      const [results, groups] = await Promise.all([
        env.DB.batch<Record<string, unknown>>([
          env.DB.prepare(
            `SELECT COUNT(*) AS total,
          ${sum("p.is_active=1", "active")},${sum("p.is_active=0", "inactive")},
          ${sum("p.is_active=1 AND p.allow_sale=1", "sellable")},
          ${sum("p.is_available=1", "published")},${sum("p.is_available=0", "unpublished")},
          ${sum("p.is_featured=1", "featured")},${sum("p.allow_sale=0", "saleDisabled")},
          ${sum(missingProductPhoto, "missingPhoto")},${sum(missingProductPrice, "missingPrice")},
          ${sum(`NOT EXISTS (${assignedProductMenu})`, "missingMenu")},
          ${sum(`NOT EXISTS (${assignedProductPrinter})`, "missingPrinter")},
          ${sum("EXISTS (SELECT 1 FROM document_tags dt WHERE dt.business_id=p.business_id AND dt.table_name='products' AND dt.document_id=p.id)", "tagged")},
          ${sum("p.require_select_employee=1", "requireEmployee")}
          FROM products p WHERE p.business_id=? AND p.deleted_at IS NULL`,
          ).bind(business),
          env.DB.prepare(
            `SELECT
          (SELECT COUNT(*) FROM categories WHERE business_id=?1) AS categories,
          (SELECT COUNT(*) FROM menus WHERE business_id=?1 AND deleted_in_admin=0) AS menus,
          (SELECT COUNT(*) FROM price_lists WHERE business_id=?1 AND is_archived=0) AS priceLists,
          (SELECT COUNT(*) FROM printers WHERE business_id=?1 AND printer_type IN ('KOT Printer','Label Printer')) AS printers`,
          ).bind(business),
          env.DB.prepare(
            `SELECT c.id,COALESCE(NULLIF(c.name_km,''),c.name) AS name,COUNT(*) AS count
          FROM products p JOIN categories c ON c.business_id=p.business_id AND c.id=p.category_id
          WHERE p.business_id=? AND p.deleted_at IS NULL GROUP BY c.id ORDER BY count DESC,name,c.id LIMIT 6`,
          ).bind(business),
          env.DB.prepare(
            `SELECT COALESCE(p.revenue_group,'') AS id,COUNT(*) AS count FROM products p
          WHERE p.business_id=? AND p.deleted_at IS NULL GROUP BY p.revenue_group ORDER BY count DESC,id LIMIT 6`,
          ).bind(business),
          env.DB.prepare(
            `SELECT p.id,p.code,COALESCE(NULLIF(p.name_km,''),p.name) AS name,
          COALESCE(NULLIF(c.name_km,''),c.name) AS categoryName,p.image_url AS imageUrl,m.object_key AS imageObjectKey,
          p.price_cents AS priceCents,p.is_active AS isActive,p.updated_at AS updatedAt
          FROM products p LEFT JOIN categories c ON c.business_id=p.business_id AND c.id=p.category_id
          LEFT JOIN media m ON m.business_id=p.business_id AND m.id=p.primary_media_id
          WHERE p.business_id=? AND p.deleted_at IS NULL ORDER BY p.updated_at DESC,p.id DESC LIMIT 6`,
          ).bind(business),
        ]),
        businessRevenueGroups(env.DB, business),
      ]);
      return {
        counts: results[0].results[0] as unknown as ProductOverviewCounts,
        structure: {
          ...(results[1].results[0] as Omit<
            ProductOverview["structure"],
            "revenueGroups"
          >),
          revenueGroups: groups.groups.filter((group) => group.enabled).length,
        },
        categories: results[2].results as ProductOverview["categories"],
        revenueGroups: results[3].results.map((row) => ({
          id: String(row.id),
          count: Number(row.count),
          name:
            groups.groups.find((group) => group.id === row.id)?.name ||
            String(row.id),
        })),
        recent: results[4].results as CachedOverview["recent"],
      };
    },
  );
  return Response.json({
    ...data,
    recent: data.recent.map(({ imageObjectKey, ...row }) => ({
      ...row,
      imageUrl: imageUrl(imageObjectKey, String(row.imageUrl || "")),
    })),
  } satisfies ProductOverview);
}
