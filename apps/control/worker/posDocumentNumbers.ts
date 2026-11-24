import { documentKinds, type BranchSeries, type DocumentKind } from "../../../shared/documentSeries";
import { bodyOf, choice, conflict, invalid, object, recordId, respond, sql, type PosContext } from "./posApiCore";

export async function branchNumbering(db: D1Database, branch: string) {
  const row = await sql(db, "SELECT document_series_json,document_series_revision FROM branches WHERE id=?", branch)
    .first<{ document_series_json: string | null; document_series_revision: number }>();
  return { series: JSON.parse(row?.document_series_json ?? "null") as BranchSeries | null, revision: row?.document_series_revision ?? 0 };
}

export async function reserveDocumentNumbers(ctx: PosContext, request: Request) {
  const body = await bodyOf(request);
  const kind = choice(body.kind, "document kind", documentKinds);
  const id = recordId(body.request_id, "range request");
  const { db, profile, localDate } = ctx;
  const branch = profile.branch_id;
  const settings = await branchNumbering(db, branch);
  if (!settings.series || body.revision !== settings.revision)
    conflict("Refresh branch document numbering.", "DOCUMENT_SERIES_CHANGED");
  const date = body.business_date;
  if (typeof date !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(date)) invalid("Invalid working date");
  const timestamp = Date.parse(date + "T00:00:00Z");
  if (!Number.isFinite(timestamp) || new Date(timestamp).toISOString().slice(0, 10) !== date) invalid("Invalid working date");
  const activeDay = await sql(db, "SELECT business_date FROM working_days WHERE branch_id=? AND closed_at IS NULL", branch).first<string>("business_date");
  const nextYear = Number(localDate.slice(0, 4)) + 1;
  if (date !== activeDay && (date < localDate.slice(0, 7) + "-01" || date > nextYear + "-12-31"))
    invalid("Choose the current or upcoming working period");
  const size = kind === "sale" ? 256 : kind === "cashier_shift" ? 16 : 8;
  const batch = await db.batch([
    sql(db, `INSERT INTO pos_range_requests SELECT ?,?,?,?,?,? WHERE NOT EXISTS (SELECT 1 FROM pos_document_ranges WHERE id=?)
      AND EXISTS(SELECT 1 FROM branches WHERE id=? AND document_series_revision=?)`, id, branch, profile.id, kind, date, size, id, branch, settings.revision),
    sql(db, `SELECT id,kind,period,prefix,digits,first_value,last_value FROM pos_document_ranges
      WHERE id=? AND branch_id=? AND profile_id=? AND kind=? AND period=substr(replace(?,'-',''),1,length(period))`, id, branch, profile.id, kind, date),
  ]);
  const range = batch[1].results[0];
  if (!range) conflict("Refresh branch document numbering.", "DOCUMENT_SERIES_CHANGED");
  return respond({range});
}

export function issueDocuments(ctx: PosContext, kind: DocumentKind, date: string,
  documents: { id: string; claim?: unknown }[]) {
  const requests = documents.map(({id, claim}) => {
    if (claim == null) return { id };
    const data = object(claim);
    const range = recordId(data.range_id, "document range");
    if (!Number.isSafeInteger(data.ordinal) || Number(data.ordinal) < 1) invalid("Invalid document ordinal");
    return { id, range, ordinal: data.ordinal };
  });
  return sql(ctx.db, `INSERT INTO pos_document_requests(resource_id,branch_id,profile_id,kind,business_date,range_id,ordinal)
    SELECT json_extract(value,'$.id'),?,?,?,?,json_extract(value,'$.range'),json_extract(value,'$.ordinal') FROM json_each(?)
    WHERE json_extract(value,'$.range') IS NOT NULL OR EXISTS(SELECT 1 FROM branches WHERE id=? AND document_series_json IS NOT NULL)`,
    ctx.profile.branch_id, ctx.profile.id, kind, date, JSON.stringify(requests), ctx.profile.branch_id);
}
