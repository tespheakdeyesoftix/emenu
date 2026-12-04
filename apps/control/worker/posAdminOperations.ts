import {
  choice,
  invalid,
  missing,
  pageOf,
  recordId,
  respond,
  sql,
} from "./posApiCore";
import { daySummary, shiftSummary } from "./posApiShiftReports";
import { expectedCounts } from "./posApiShifts";
import { operationSummaryReport } from "./posOperationSummary";
import { cachedReportData, cachedReportResponse } from "./saleReportCache";
import type {
  OperationKind,
  OperationOptions,
  OperationRecord,
} from "../../../shared/posOperations";

function operationNames(alias: string) {
  return ["opened", "closed"]
    .map(
      (event) => `(SELECT u.display_name FROM users u
    JOIN memberships m ON m.user_id=u.id AND m.business_id=${alias}.business_id
    WHERE u.id=${alias}.${event}_by) AS ${event}_by_name`,
    )
    .join(",");
}

function operationQuery(kind: OperationKind) {
  const days = kind === "working-days";
  const alias = days ? "d" : "s";
  const date = days
    ? "d.business_date"
    : "coalesce(d.business_date,s.business_date,date(s.opened_at))";
  const from = days
    ? "FROM working_days d JOIN branches b ON b.id=d.branch_id AND b.business_id=d.business_id JOIN businesses business ON business.id=d.business_id"
    : `FROM cashier_shifts s JOIN branches b ON b.id=s.branch_id AND b.business_id=s.business_id
       JOIN businesses business ON business.id=s.business_id
       JOIN pos_profiles p ON p.id=s.profile_id AND p.business_id=s.business_id
       LEFT JOIN working_days d ON d.id=s.working_day_id AND d.business_id=s.business_id`;
  const fields = `${alias}.id,${alias}.document_number,${alias}.branch_id,b.name AS branch_name,
    ${date} AS business_date,${days ? "d.timezone" : "coalesce(d.timezone,business.timezone)"} AS timezone,
    ${alias}.opened_at,${alias}.closed_at,${alias}.base_currency,
    ${operationNames(alias)},${
      days
        ? `(SELECT count(*) FROM cashier_shifts h WHERE h.working_day_id=d.id) AS shift_count,
         (SELECT count(*) FROM cashier_shifts h WHERE h.working_day_id=d.id AND h.closed_at IS NULL) AS open_shift_count`
        : `s.profile_id,p.name AS profile_name,s.working_day_id,d.document_number AS working_day_number,
         s.exchange_rate,s.note,(SELECT count(*) FROM cashier_shift_closing_counts c WHERE c.shift_id=s.id AND c.variance_minor<>0) AS variance_rows`
    }`;
  return { alias, date, from, fields };
}

export async function cashierPickerRevision(db: D1Database, businessId: string) {
  return await sql(db, "SELECT cashier_picker_token FROM businesses WHERE id=?", businessId).first<string>("cashier_picker_token")
    ?? await sql(db, `UPDATE businesses SET cashier_picker_token=coalesce(cashier_picker_token,?) WHERE id=?
      RETURNING cashier_picker_token`, crypto.randomUUID(), businessId).first<string>("cashier_picker_token");
}

async function operationDirectory(db: D1Database, businessId: string): Promise<OperationOptions> {
  const [branches, profiles] = await db.batch([
    sql(
      db,
      "SELECT id,name FROM branches WHERE business_id=? ORDER BY name,id",
      businessId,
    ),
    sql(
      db,
      "SELECT id,name,branch_id FROM pos_profiles WHERE business_id=? ORDER BY name,id",
      businessId,
    ),
  ]);
  return { branches: branches.results as OperationOptions["branches"], profiles: profiles.results as OperationOptions["profiles"] };
}

export function cachedOperationDirectory(db: D1Database, url: URL, businessId: string) {
  return cachedReportData(db, url, businessId, ["operation-directory-v1"], () => operationDirectory(db, businessId),
    undefined, () => cashierPickerRevision(db, businessId));
}

export async function readOperationOptions(db: D1Database, url: URL, businessId: string) {
  const { data, status } = await cachedOperationDirectory(db, url, businessId);
  const response = respond(data);
  response.headers.set("X-Report-Cache", status);
  return response;
}

function validDate(value: string) {
  if (
    !/^\d{4}-\d{2}-\d{2}$/.test(value) ||
    !Number.isFinite(Date.parse(value + "T00:00:00Z")) ||
    new Date(value + "T00:00:00Z").toISOString().slice(0, 10) !== value
  )
    invalid("Choose a valid business date");
}

export async function readBusinessOperations(
  db: D1Database,
  url: URL,
  businessId: string,
  kind: OperationKind,
) {
  const { alias, date, from, fields } = operationQuery(kind);
  const filters = [`${alias}.business_id=?`];
  const values: unknown[] = [businessId];
  const params = url.searchParams;
  const status = params.get("status");
  if (status !== null) {
    choice(status, "status", ["open", "closed"] as const);
    filters.push(
      `${alias}.closed_at IS ${status === "open" ? "NULL" : "NOT NULL"}`,
    );
  }
  const start = params.get("business_date_from"),
    end = params.get("business_date_to");
  for (const [value, comparison] of [
    [start, ">="],
    [end, "<="],
  ] as const) {
    if (value !== null) {
      validDate(value);
      filters.push(`${date}${comparison}?`);
      values.push(value);
    }
  }
  if (start && end && start > end)
    invalid("The start date must be on or before the end date");
  for (const field of [
    "branch_id",
    ...(kind === "cashier-shifts" ? ["profile_id", "working_day_id"] : []),
  ]) {
    const value = params.get(field);
    if (value !== null) {
      recordId(value, field);
      filters.push(`${alias}.${field}=?`);
      values.push(value);
    }
  }
  const query = (params.get("query") ?? "").trim();
  if (query.length > 120) invalid("Search must be 120 characters or less");
  if (query) {
    filters.push(`instr(lower(coalesce(${alias}.document_number,'')||' '||${alias}.id||' '||b.name||' '||
      coalesce((SELECT u.display_name FROM users u JOIN memberships m ON m.user_id=u.id AND m.business_id=${alias}.business_id WHERE u.id=${alias}.opened_by),'')||' '||
      coalesce((SELECT u.display_name FROM users u JOIN memberships m ON m.user_id=u.id AND m.business_id=${alias}.business_id WHERE u.id=${alias}.closed_by),'')${kind === "cashier-shifts" ? "||' '||p.name||' '||coalesce(s.note,'')||' '||coalesce(d.document_number,'')" : ""}),lower(?))>0`);
    values.push(query);
  }
  const where = `${from} WHERE ${filters.join(" AND ")}`;
  const [page, total] = await Promise.all([
    pageOf(
      db,
      url,
      "records",
      `SELECT ${fields} ${where} ORDER BY ${alias}.opened_at DESC,${alias}.id DESC`,
      values,
    ),
    sql(db, `SELECT count(*) AS total ${where}`, ...values).first<number>(
      "total",
    ),
  ]);
  return respond({ ...page, total: total ?? 0 });
}

export async function readOperationRecord(db: D1Database, businessId: string, kind: OperationKind, id: string) {
  const { alias, from, fields } = operationQuery(kind);
  const record = await sql(
    db,
    `SELECT ${fields} ${from} WHERE ${alias}.business_id=? AND ${alias}.id=?`,
    businessId,
    id,
  ).first<OperationRecord>();
  if (!record)
    missing(kind === "working-days" ? "Working day" : "Cashier shift");
  return record;
}

export async function readBusinessOperationDetail(
  db: D1Database,
  businessId: string,
  role: string,
  kind: OperationKind,
  id: string,
  report = false,
  url?: URL,
) {
  const record = await readOperationRecord(db, businessId, kind, id);
  if (report) {
    const load = async () => respond(await operationSummaryReport(db, businessId, role, kind, record));
    if (url && record.closed_at && Date.parse(record.closed_at) <= Date.now())
      return cachedReportResponse(db, url, businessId, ["closed-operation", kind, role, record], load);
    return load();
  }
  const context = { db, now: new Date().toISOString(), identity: { role } };
  if (kind === "working-days") {
    const shiftQuery = operationQuery("cashier-shifts");
    const [summary, shifts] = await Promise.all([
      daySummary(context, id, false, false),
      sql(
        db,
        `SELECT ${shiftQuery.fields} ${shiftQuery.from} WHERE s.business_id=? AND s.working_day_id=? ORDER BY s.opened_at,s.id`,
        businessId,
        id,
      ).all(),
    ]);
    return respond({
      record,
      summary: {
        ...summary,
        shifts: shifts.results,
        drawer_counts: [],
        movements: [],
      },
    });
  }
  const [summary, counts, movements] = await Promise.all([
    shiftSummary(context, id, false, false, expectedCounts(db, id)),
    sql(
      db,
      "SELECT * FROM cashier_shift_closing_counts WHERE shift_id=? ORDER BY payment_type_id,currency",
      id,
    ).all(),
    sql(
      db,
      `SELECT f.id,f.kind,f.currency,f.amount_minor,f.created_at,f.reason,u.display_name AS created_by_name
      FROM cash_floats f LEFT JOIN memberships m ON m.user_id=f.created_by AND m.business_id=?
      LEFT JOIN users u ON u.id=m.user_id WHERE f.shift_id=? ORDER BY f.created_at,f.id`,
      businessId,
      id,
    ).all(),
  ]);
  return respond({
    record,
    summary: {
      ...summary,
      closing_counts: counts.results,
      movements: movements.results,
      shifts: [],
      open_bills: [],
    },
  });
}
