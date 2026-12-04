import { catalogProductQuery } from "./posApiCatalog";
import { invalid, sql } from "./posApiCore";
import { emptyMetrics } from "./saleSummaryMath";
import type { SaleSummaryFilters } from "../../../shared/saleSummaryReport";
import type { SaleReportRow } from "../../../shared/saleReports";

export async function noSaleProductRows(
  db: D1Database,
  businessId: string,
  filters: SaleSummaryFilters,
  saleJoins: string,
  positiveSaleClause: string,
  saleValues: unknown[],
): Promise<SaleReportRow[]> {
  // Share the live POS catalog's active trees, exclusions and branch portion eligibility.
  const profiles = (
    await sql(
      db,
      `SELECT branch_id,config_json FROM pos_profiles
    WHERE business_id=? AND is_active=1 AND (?='' OR branch_id=?) AND (?='' OR id=?)`,
      businessId,
      filters.branch_id,
      filters.branch_id,
      filters.profile_id,
      filters.profile_id,
    ).all<{ branch_id: string; config_json: string }>()
  ).results;
  if (!profiles.length && filters.profile_id) return [];
  if (!profiles.length) {
    const branches = (
      await sql(
        db,
        "SELECT id FROM branches WHERE business_id=? AND (?='' OR id=?)",
        businessId,
        filters.branch_id,
        filters.branch_id,
      ).all<{ id: string }>()
    ).results;
    profiles.push(
      ...branches.map((branch) => ({
        branch_id: branch.id,
        config_json: '{"catalog_mode":"category","selected_ids":null}',
      })),
    );
  }
  const rows = new Map<string, SaleReportRow>();
  const seenScopes = new Set<string>();
  for (const profile of profiles) {
    const config = JSON.parse(profile.config_json);
    const key = JSON.stringify([profile.branch_id, config.catalog_mode, config.selected_ids]);
    if (seenScopes.has(key)) continue;
    seenScopes.add(key);
    const scope = catalogProductQuery(businessId, config);
    const products = await sql(
      db,
      `SELECT catalog.id,catalog.name FROM (${scope.products}) catalog
      WHERE catalog.id NOT IN (SELECT sold.product_id ${saleJoins}
        JOIN sale_products sold ON sold.sale_id=s.id
        WHERE ${positiveSaleClause} AND s.reverses_sale_id IS NULL AND sold.product_id IS NOT NULL
          AND sold.status<>'void' AND sold.quantity>0
          ${filters.revenue_group ? "AND sold.revenue_group=?" : ""})
        ${filters.revenue_group ? "AND catalog.revenueGroup=?" : ""} LIMIT 50001`,
      ...scope.params,
      profile.branch_id,
      ...saleValues,
      ...(filters.revenue_group
        ? [filters.revenue_group, filters.revenue_group]
        : []),
    ).all<{ id: string; name: string }>();
    for (const product of products.results)
      rows.set(product.id, {
        ...emptyMetrics(),
        id: product.id,
        label: product.name,
      });
    if (rows.size > 50_000)
      invalid(
        "This report exceeds 50,000 products. Narrow the branch or POS profile.",
      );
  }
  return [...rows.values()];
}
