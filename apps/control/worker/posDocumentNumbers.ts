import {
  documentKinds,
  type DocumentKind,
} from "../../../shared/documentSeries";
import { seriesConfigFields, seriesTableByKind } from "../../../shared/managedDocumentSeries";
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
type DocumentIssueEvent = "submit" | "print_bill" | "close_order";
type DocumentRequest = { id: string; range?: string; ordinal?: number };

function shouldIssueDocument(ctx: PosContext, kind: DocumentKind, event: DocumentIssueEvent) {
  return kind !== "sale" || event === "close_order" ||
    (event === "print_bill" && ctx.config.sale_document_number_on !== "close_order");
}

function documentSeriesId(ctx: PosContext, kind: DocumentKind) {
  const seriesId = ctx.config[seriesConfigFields[kind]];
  if (!seriesId)
    conflict(
      "Select a document series in this POS profile first.",
      "DOCUMENT_SERIES_REQUIRED",
    );
  return seriesId;
}

function documentRequest(id: string, claim: unknown): DocumentRequest {
  if (claim == null) return { id };
  const data = object(claim);
  const range = recordId(data.range_id, "document range");
  if (!Number.isSafeInteger(data.ordinal) || Number(data.ordinal) < 1)
    invalid("Invalid document ordinal");
  return { id, range, ordinal: Number(data.ordinal) };
}

function insertDocumentRequests(
  ctx: PosContext,
  kind: DocumentKind,
  date: string,
  seriesId: string,
  requests: DocumentRequest[],
  recovery?: { where?: string; bindings?: unknown[] },
) {
  const ordinal = "json_extract(request.value,'$.ordinal')";
  const range = "json_extract(request.value,'$.range')";
  // Place only an eligible reservation on the request. A NULL range and ordinal
  // tell the trigger to issue a server number or keep the number already issued.
  const reservation = recovery ? `LEFT JOIN pos_document_ranges r ON r.id=${range}
    AND r.branch_id=?1 AND r.profile_id=?2 AND r.kind=?3
    AND ${ordinal} BETWEEN r.first_value AND r.last_value
    AND r.period=substr(replace(?4,'-',''),1,length(r.period))` : "";
  return sql(
    ctx.db,
    `INSERT INTO pos_document_requests(resource_id,branch_id,profile_id,kind,business_date,range_id,ordinal,series_id)
    SELECT json_extract(request.value,'$.id'),?1,?2,?3,?4,
      ${recovery ? "r.id" : range},${recovery ? `CASE WHEN r.id IS NOT NULL THEN ${ordinal} END` : ordinal},?5
    FROM json_each(?6) request ${reservation} ${recovery?.where ?? ""}`,
    ctx.profile.branch_id,
    ctx.profile.id,
    kind,
    date,
    seriesId,
    JSON.stringify(requests),
    ...(recovery?.bindings ?? []),
  );
}

export function issueDocuments(
  ctx: PosContext,
  kind: DocumentKind,
  date: string,
  documents: { id: string; claim?: unknown }[],
  event: DocumentIssueEvent = "submit",
) {
  if (!shouldIssueDocument(ctx, kind, event)) return sql(ctx.db, "SELECT 1");
  const seriesId = documentSeriesId(ctx, kind);
  const requests = documents.map(({ id, claim }) => documentRequest(id, claim));
  return insertDocumentRequests(ctx, kind, date, seriesId, requests);
}

export function savedOfflineDocumentNumber(value: unknown) {
  return typeof value === "string" && value.trim() && value.length <= 120 &&
    !/[\u0000-\u001f\u007f]/u.test(value) ? value : null;
}

export function issueRegisterDocument(
  ctx: PosContext,
  kind: DocumentKind,
  date: string,
  id: string,
  body: Record<string, unknown>,
  event: DocumentIssueEvent = "submit",
) {
  const claim = body.document_claim;
  if (!shouldIssueDocument(ctx, kind, event) || ctx.storeImport?.resourceId !== id || claim == null) {
    return [issueDocuments(ctx, kind, date, [{ id, claim }], event)];
  }
  const seriesId = documentSeriesId(ctx, kind);
  const request = documentRequest(id, claim);
  const number = savedOfflineDocumentNumber(body.document_number);
  const ordinal = request.ordinal!;
  if (number === null || ordinal > 999999999999 || !number.endsWith(String(ordinal))) {
    return [insertDocumentRequests(ctx, kind, date, seriesId, [request], {})];
  }

  const table = seriesTableByKind[kind];
  const { db, identity, profile } = ctx;
  const profileScope = kind === "working_day" ? "" : " AND profile_id=?";
  const eligible = `id=? AND business_id=? AND branch_id=?${profileScope}
    AND NOT EXISTS (SELECT 1 FROM pos_document_ranges WHERE id=?)
    AND EXISTS (SELECT 1 FROM document_series
      WHERE id=? AND business_id=? AND table_name=? AND allow_duplicate_numbers=1)`;
  const bindings = [
    id, identity.business_id, profile.branch_id,
    ...(profileScope ? [profile.id] : []),
    request.range, seriesId, identity.business_id, table,
  ];
  // The reset can delete a previously issued offline range. Only the store
  // journal can preserve its saved number, in the same batch as the import.
  // A known range still goes through all normal branch, period and ordinal checks.
  return [
    sql(db, `UPDATE ${table} SET document_number=? WHERE ${eligible} AND document_number IS NULL`,
      number, ...bindings),
    insertDocumentRequests(ctx, kind, date, seriesId, [request], {
      where: `WHERE NOT EXISTS (SELECT 1 FROM ${table} WHERE ${eligible} AND document_number=? COLLATE BINARY)`,
      bindings: [...bindings, number],
    }),
  ];
}
