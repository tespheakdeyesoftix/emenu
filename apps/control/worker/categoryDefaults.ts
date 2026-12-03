import { inheritedCategoryDefaults, type CategoryDefaults } from "../../../shared/categoryDefaults";
import { renderSeriesTemplate, seriesPeriod, type ManagedDocumentSeries } from "../../../shared/managedDocumentSeries";
import { invalid, recordId, sql } from "./posApiCore";

export async function categoryDefaults(db: D1Database, businessId: string, categoryId: string) {
  const { results } = await sql(db, "SELECT id,parent_id AS parentId,default_revenue_group AS defaultRevenueGroup,product_code_series_id AS productCodeSeriesId FROM categories WHERE business_id=?", businessId).all<CategoryDefaults>();
  return inheritedCategoryDefaults(results, categoryId);
}
export async function categoryProductSeries(db: D1Database, businessId: string, value: unknown, existing?: string | null): Promise<string | null> {
  if (value === undefined) return existing ?? null;
  if (value === null || (typeof value === "string" && !value.trim())) return null;
  const id = recordId(value, "product code series");
  if (!await sql(db, "SELECT 1 FROM document_series WHERE business_id=? AND id=? AND table_name='products'", businessId, id).first())
    invalid("Choose a Product document series from this business");
  return id;
}
// Find the first gap at or above the requested counter, including after a reset.
export async function nextProductCode(db: D1Database, series: Pick<ManagedDocumentSeries, "business_id" | "template" | "digits" | "current" | "current_period" | "reset">, date: string, current?: number) {
  const prefix = renderSeriesTemplate(series.template, date);
  const start = (current ?? (series.current_period === seriesPeriod(series.reset, date) ? series.current : 0)) + 1;
  const next = await sql(db, `WITH used(n) AS (
    SELECT CAST(substr(code,length(?2)+1) AS INTEGER) FROM products WHERE business_id=?1
    AND code=?2||printf('%0*d',?3,CAST(substr(code,length(?2)+1) AS INTEGER)) COLLATE NOCASE),
    candidates(n) AS (SELECT ?4 UNION SELECT n+1 FROM used WHERE n>=?4)
    SELECT min(n) AS n FROM candidates WHERE n BETWEEN 1 AND 999999999999 AND NOT EXISTS(SELECT 1 FROM used WHERE used.n=candidates.n)`,
    series.business_id, prefix, series.digits, start).first<number | null>("n");
  return next == null ? null : prefix + String(next).padStart(series.digits, "0");
}
