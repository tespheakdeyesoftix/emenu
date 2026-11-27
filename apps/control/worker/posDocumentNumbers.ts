import {
  documentKinds,
  type DocumentKind,
} from "../../../shared/documentSeries";
import { seriesConfigFields } from "../../../shared/managedDocumentSeries";
import {
  bodyOf,
  choice,
  conflict,
  invalid,
  object,
  recordId,
  respond,
  sql,
  type PosContext,
} from "./posApiCore";
import { documentSeriesOptions } from "./posDocumentSeries";

export async function profileNumbering(ctx: PosContext) {
  const rows = await documentSeriesOptions(ctx.db, ctx.identity.business_id);
  return {
    revision: ctx.profile.version,
    series: Object.fromEntries(
      documentKinds.flatMap((kind) => {
        const row = rows.find(
          (row) => row.id === ctx.config[seriesConfigFields[kind]],
        );
        return row
          ? [
              [
                kind,
                {
                  id: row.id,
                  name: row.name,
                  pattern: row.template,
                  digits: row.digits,
                  reset: row.reset,
                  revision: row.revision,
                  allow_duplicate_numbers: row.allow_duplicate_numbers ?? false,
                },
              ],
            ]
          : [];
      }),
    ),
  };
}
export async function reserveDocumentNumbers(
  ctx: PosContext,
  request: Request,
) {
  const body = await bodyOf(request),
    kind = choice(body.kind, "document kind", documentKinds),
    id = recordId(body.request_id, "range request");
  const { db, profile, localDate } = ctx,
    branch = profile.branch_id;
  const date = body.business_date;
  if (
    typeof date !== "string" ||
    !/^\d{4}-\d{2}-\d{2}$/.test(date) ||
    !Number.isFinite(Date.parse(date + "T00:00:00Z")) ||
    new Date(date + "T00:00:00Z").toISOString().slice(0, 10) !== date
  )
    invalid("Invalid working date");
  const prior = await sql(
    db,
    "SELECT * FROM pos_document_ranges WHERE id=?",
    id,
  ).first<{
    branch_id: string;
    profile_id: string;
    kind: string;
    period: string;
  }>();
  if (prior) {
    if (
      prior.branch_id !== branch ||
      prior.profile_id !== profile.id ||
      prior.kind !== kind ||
      prior.period !== date.replaceAll("-", "").slice(0, prior.period.length)
    )
      conflict(
        "This range request belongs to another register or period.",
        "INVALID_DOCUMENT_RANGE",
      );
    return respond({ range: prior });
  }
  const seriesId = ctx.config[seriesConfigFields[kind]];
  if (!seriesId)
    conflict(
      "Select a document series in this POS profile first.",
      "DOCUMENT_SERIES_REQUIRED",
    );
  if (
    body.revision !== profile.version ||
    (body.series_id !== undefined && body.series_id !== seriesId)
  )
    conflict(
      "Refresh this profile's document series.",
      "DOCUMENT_SERIES_CHANGED",
    );
  const series = await sql(
    db,
    "SELECT revision FROM document_series WHERE id=? AND business_id=?",
    seriesId,
    ctx.identity.business_id,
  ).first<{ revision: number }>();
  if (!series)
    conflict(
      "Refresh this profile's document series.",
      "DOCUMENT_SERIES_CHANGED",
    );
  const activeDay = await sql(
    db,
    "SELECT business_date FROM working_days WHERE branch_id=? AND closed_at IS NULL",
    branch,
  ).first<string>("business_date");
  if (
    date !== activeDay &&
    (date < localDate.slice(0, 7) + "-01" ||
      date > Number(localDate.slice(0, 4)) + 1 + "-12-31")
  )
    invalid("Choose the current or upcoming working period");
  const size = kind === "sale" ? 256 : kind === "cashier_shift" ? 16 : 8;
  const batch = await db.batch([
    sql(
      db,
      `INSERT INTO pos_range_requests(id,branch_id,profile_id,kind,business_date,size,series_id)
      SELECT ?,?,?,?,?,?,? WHERE NOT EXISTS(SELECT 1 FROM pos_document_ranges WHERE id=?) AND EXISTS(SELECT 1 FROM document_series s JOIN pos_profiles p ON p.business_id=s.business_id
        WHERE s.id=? AND s.revision=? AND p.id=? AND p.version=?)`,
      id,
      branch,
      profile.id,
      kind,
      date,
      size,
      seriesId,
      id,
      seriesId,
      series.revision,
      profile.id,
      profile.version,
    ),
    sql(
      db,
      "SELECT * FROM pos_document_ranges WHERE id=? AND branch_id=? AND profile_id=? AND kind=? AND period=substr(replace(?,'-',''),1,length(period))",
      id,
      branch,
      profile.id,
      kind,
      date,
    ),
  ]);
  const range = batch[1].results[0];
  if (!range)
    conflict(
      "Refresh this profile's document series.",
      "DOCUMENT_SERIES_CHANGED",
    );
  return respond({ range });
}
export function issueDocuments(
  ctx: PosContext,
  kind: DocumentKind,
  date: string,
  documents: { id: string; claim?: unknown }[],
  event: "submit" | "print_bill" | "close_order" = "submit",
) {
  if (
    kind === "sale" &&
    (event === "submit" ||
      (event === "print_bill" &&
        ctx.config.sale_document_number_on === "close_order"))
  )
    return sql(ctx.db, "SELECT 1");
  const seriesId = ctx.config[seriesConfigFields[kind]];
  if (!seriesId)
    conflict(
      "Select a document series in this POS profile first.",
      "DOCUMENT_SERIES_REQUIRED",
    );
  const requests = documents.map(({ id, claim }) => {
    if (claim == null) return { id };
    const data = object(claim),
      range = recordId(data.range_id, "document range");
    if (!Number.isSafeInteger(data.ordinal) || Number(data.ordinal) < 1)
      invalid("Invalid document ordinal");
    return { id, range, ordinal: data.ordinal };
  });
  return sql(
    ctx.db,
    `INSERT INTO pos_document_requests(resource_id,branch_id,profile_id,kind,business_date,range_id,ordinal,series_id)
    SELECT json_extract(value,'$.id'),?,?,?,?,json_extract(value,'$.range'),json_extract(value,'$.ordinal'),? FROM json_each(?)`,
    ctx.profile.branch_id,
    ctx.profile.id,
    kind,
    date,
    seriesId,
    JSON.stringify(requests),
  );
}
