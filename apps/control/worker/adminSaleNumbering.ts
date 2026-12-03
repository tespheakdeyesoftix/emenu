import type { ManagedDocumentSeries } from "../../../shared/managedDocumentSeries";
import {
  renderSeriesTemplate,
  seriesPeriod,
} from "../../../shared/managedDocumentSeries";
import type {
  SaleDocumentDuplicates,
  SaleDocumentMatch,
} from "../../../shared/saleDocumentNumbers";
import {
  invalid,
  missing,
  optionalText,
  recordId,
  sql,
  type Guard,
  type PosContext,
} from "./posApiCore";
import type { AdminSaleRow } from "./adminSaleContext";

export function saleDocumentNumber(value: unknown) {
  const number = optionalText(value, "document number", 120);
  if (number && /[\u0000-\u001f\u007f]/.test(number))
    invalid("Document numbers cannot contain control characters");
  return number;
}
export async function duplicateSaleDocuments(
  db: D1Database,
  businessId: string,
  number: string | null | undefined,
  excludeId = "",
): Promise<SaleDocumentDuplicates> {
  if (!number?.trim()) return { duplicate_sales: [], duplicate_count: 0 };
  const result = await sql(
    db,
    `SELECT s.id,s.document_number,b.name AS branch_name,s.business_date,s.customer_name,s.status,COUNT(*) OVER() AS match_count
    FROM sales s JOIN branches b ON b.id=s.branch_id AND b.business_id=s.business_id
    WHERE s.business_id=? AND s.document_number=? COLLATE NOCASE AND s.id<>?
    ORDER BY s.created_at DESC,s.id DESC LIMIT 100`,
    businessId,
    number.trim(),
    excludeId,
  ).all<SaleDocumentMatch & { match_count: number }>();
  return {
    duplicate_count: result.results[0]?.match_count ?? 0,
    duplicate_sales: result.results.map(({ match_count, ...sale }) => sale),
  };
}

export async function prepareAdminSaleNumber(
  context: PosContext,
  body: Record<string, unknown>,
  existing: AdminSaleRow | null,
  date: string,
  saleId: string,
  commandKey: string,
  guard: Guard,
) {
  const { db, identity, profile, now } = context;
  const seriesId =
    body.document_series_id === undefined
      ? (existing?.document_series_id ?? null)
      : body.document_series_id
        ? recordId(body.document_series_id, "document series")
        : null;
  const series = seriesId
    ? await sql(
        db,
        "SELECT * FROM document_series WHERE business_id=? AND id=? AND table_name='sales'",
        identity.business_id,
        seriesId,
      ).first<ManagedDocumentSeries>()
    : null;
  if (seriesId && !series) missing("Sales document series");
  if (series) {
    guard.query +=
      " AND EXISTS(SELECT 1 FROM document_series WHERE business_id=? AND id=? AND table_name='sales' AND revision=?)";
    guard.params.push(identity.business_id, series.id, series.revision);
  }
  const number =
    body.document_number === undefined
      ? (existing?.document_number ?? null)
      : saleDocumentNumber(body.document_number);
  const before: D1PreparedStatement[] = [],
    after: D1PreparedStatement[] = [];
  if (number)
    return {
      document_number: number,
      document_series_id: seriesId,
      before,
      after,
    };
  if (!series) {
    const period = date.slice(0, 7).replace("-", "");
    before.push(
      sql(
        db,
        "INSERT INTO admin_sale_counters(business_id,period,last_value) VALUES(?,?,1) ON CONFLICT(business_id,period) DO UPDATE SET last_value=last_value+1",
        identity.business_id,
        period,
      ),
    );
    after.push(
      sql(
        db,
        "UPDATE sales SET document_number='ADM-'||?||'-'||printf('%06d',(SELECT last_value FROM admin_sale_counters WHERE business_id=? AND period=?)) WHERE id=? AND business_id=?",
        period,
        identity.business_id,
        period,
        saleId,
        identity.business_id,
      ),
    );
  } else {
    const period = seriesPeriod(series.reset, date),
      prefix = renderSeriesTemplate(series.template, date);
    const rangeId = "admin-sale:" + saleId + ":" + commandKey;
    // Use the same allocation floors and shared range ledger as native POS.
    // The range is owned by this admin invoice, without creating a POS profile.
    before.push(
      sql(
        db,
        `INSERT INTO pos_document_ranges(id,branch_id,profile_id,kind,period,prefix,digits,first_value,last_value,series_id,series_epoch)
      SELECT ?,?,?,'sale',?,?,digits,high+1,high+1,id,counter_epoch FROM (
        SELECT s.*,max(CASE WHEN current_period=? THEN current ELSE 0 END,
          COALESCE((SELECT MAX(r.last_value) FROM pos_document_ranges r WHERE r.series_id=s.id AND r.series_epoch=s.counter_epoch AND r.period=?),0),
          CASE WHEN s.allow_duplicate_numbers=1 THEN 0 ELSE COALESCE((SELECT MAX(r.last_value) FROM pos_document_ranges r
            JOIN branches b ON b.id=r.branch_id WHERE b.business_id=s.business_id AND r.kind='sale' AND r.prefix=?),0) END) AS high
        FROM document_series s WHERE s.id=? AND s.business_id=? AND s.table_name='sales')`,
        rangeId,
        profile.branch_id,
        "admin:" + saleId,
        period,
        prefix,
        period,
        period,
        prefix,
        series.id,
        identity.business_id,
      ),
    );
    before.push(
      sql(
        db,
        `UPDATE document_series SET current=(SELECT last_value FROM pos_document_ranges WHERE id=?),
      current_period=?,updated_at=? WHERE id=? AND business_id=?`,
        rangeId,
        period,
        now,
        series.id,
        identity.business_id,
      ),
    );
    after.push(
      sql(
        db,
        `UPDATE sales SET document_number=(SELECT prefix||printf('%0*d',digits,first_value) FROM pos_document_ranges WHERE id=?)
      WHERE id=? AND business_id=?`,
        rangeId,
        saleId,
        identity.business_id,
      ),
    );
  }
  return { document_number: null, document_series_id: seriesId, before, after };
}
