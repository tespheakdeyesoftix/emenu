import { pendingSaleStatuses } from "../../../shared/pendingSales";
import { branchScopeKey } from "./branchAccess";
import { posExchangeRateString } from './currencyExchanges';
import { readSaleActivity } from "../../../shared/saleActivity";
import { duplicateSaleDocuments } from "./adminSaleNumbering";
import { salePaidMinorSql, salePaymentFieldsSql } from "./adminSalePayments";
import { chooseDeliveryCompany, deliveryCompanyNameSql } from "./posDeliveryCompanies";
import { issueDocuments, issueRegisterDocument, savedOfflineDocumentNumber } from "./posDocumentNumbers";
import { planSaleCommissions, saleCommissionFields, savedSaleCommissions } from "./saleCommissionStorage";
import { serviceDurationMinutes } from "./serviceDuration";
import { serviceTimingsJson, startSubmittedServiceTimings } from "./saleServiceTiming";
import { chooseSaleType, guardSaleTypes, saleTypeNameSql } from "./posSaleTypes";
import { guardWorkingDaySales } from "./workingDayLimits";
import { requirePosPermission, requireLinePermissions } from "./posPermissions";
import type { PosTaxRule } from "../../../shared/posProfile";
import type { Env } from "./index";
import { lineGross, saleLineEdits, saleLines, saleLineTotals, saleQuantity, secondaryToPrimary, primaryToSecondary } from "./posApiCatalog";
import { readTaxRules } from "./posApiTaxRules";
import {
  boolean,
  choice,
  conflict,
  currencyOf,
  integer,
  invalid,
  jsonRow,
  list,
  MAX_AMOUNT,
  missing,
  newId,
  object,
  optionalText,
  pageOf,
  pagination,
  paymentTypes,
  registerTaxSettings,
  promoteProfile,
  recordId,
  respond,
  sql,
  string,
  type Command,
  type Guard,
  type PaymentType,
  type PosContext,
  type PosCurrency,
  type PosDependencies,
} from "./posApiCore";
import {
  currentOperations,
  openGuard,
  operatingContext,
  updateShiftActivity,
} from "./posApiShifts";

export const amountColumns = [
  "subtotal_minor", "discount_minor", "tax_1_amount", "tax_2_amount",
  "tax_3_amount", "tax_minor", "total_minor",
] as const;
const amountFields = amountColumns.join(" ");
const amountInserts = amountColumns.map(() => "?").join(",");
const amountReversal = amountColumns.map((column) => "-" + column).join(",");
const calculatedAmounts = "total_tax_amount total_amount";
const salesColumns = `id sale_type delivery_company document_number branch_id profile_id working_day_id shift_id reverses_sale_id status revision business_date
  currency secondary_exchange_rate tax_mode tax_rate_bps ${amountFields} ${calculatedAmounts} tip_minor currency_rounding_minor currency_rounding_rule table_id table_code
  table_label guest_cover customer_id customer_name note reason created_at created_by updated_at updated_by settled_at settled_by
  split_root_id split_rounding_minor`;
const lineColumns = `id line_number product_id revenue_group product_code product_name portion_id portion_name service_duration_min
  price_list_id quantity unit unit_price_minor ${amountFields} note price_change_reason free_reason discount_bps discount_note`;
const savedLineColumns = `${lineColumns} base_price_override_minor is_free allow_discount`;
const paymentColumns = `id line_number payment_type_id payment_type_name payment_kind currency
  entry_type amount_minor reference reverses_payment_id payment_type_group`;
const reversalId = "(SELECT r.id FROM sales r WHERE r.reverses_sale_id=s.id)";
const orderColumns = "line_key order_session ordered_at ordered_by ordered_by_name";
const savedOrderLinesSql = `SELECT *,json(modifiers_json) AS modifiers
  FROM sale_products WHERE sale_id=? AND status<>'void' ORDER BY line_number`;
const lineJson = jsonRow("l", `${lineColumns} ${calculatedAmounts} status ${orderColumns} void_reason`, {
  sale_id: "l.sale_id",
  service_timings: `json(${serviceTimingsJson("l.id")})`,
  ...saleCommissionFields("l"),
  category_id: "l.category_id",
  category_name: "l.category_name",
  modifiers: "json(l.modifiers_json)",
  base_price_override_minor: "l.base_price_override_minor",
  allow_discount: "json(CASE WHEN l.allow_discount=1 THEN 'true' ELSE 'false' END)",
  is_free: "json(CASE WHEN l.is_free=1 THEN 'true' ELSE 'false' END)",
});
const paymentJson = jsonRow("p", paymentColumns, { sale_id: "p.sale_id" });
const actorNames = {
  created_by_name: "COALESCE(NULLIF(json_extract(s.receipt_json,'$.created_by_name'),''),(SELECT display_name FROM users WHERE id=s.created_by))",
  closed_by_name: "json_extract(s.receipt_json,'$.closed_by_name')",
};
const actorNameColumns = Object.entries(actorNames).map(([name, expression]) => expression + " AS " + name).join(",");

// Older open sales only acquired shift_id at settlement. Resolve their opening
// shift when the creation time and first order are both inside one shift.
const openingShiftSql = `CASE
  WHEN json_type(s.receipt_json,'$.opening_shift_id') IS NOT NULL THEN json_extract(s.receipt_json,'$.opening_shift_id')
  WHEN s.shift_id IS NOT NULL OR s.status NOT IN ('open','submitted','bill_requested') THEN s.shift_id
  ELSE (SELECT CASE WHEN COUNT(*)=1 THEN MIN(h.id) END FROM cashier_shifts h
    WHERE h.business_id=s.business_id AND h.profile_id=s.profile_id AND h.working_day_id IS s.working_day_id
      AND julianday(s.created_at)>=julianday(h.opened_at)
      AND (h.closed_at IS NULL OR julianday(s.created_at)<julianday(h.closed_at))
      AND EXISTS (SELECT 1 FROM sale_products l WHERE l.sale_id=s.id AND l.ordered_at IS NOT NULL)
      AND NOT EXISTS (SELECT 1 FROM sale_products l WHERE l.sale_id=s.id AND
        (julianday(l.ordered_at) IS NULL OR julianday(l.ordered_at)<julianday(h.opened_at))))
  END`;

const saleJson = jsonRow("s", salesColumns, {
  opening_shift_id: openingShiftSql,
  ...actorNames,
  business_id: "s.business_id",
  sale_type_name: saleTypeNameSql(),
  delivery_company_name: deliveryCompanyNameSql(),
  additional_table_bill: "json(CASE WHEN s.additional_table_bill=1 THEN 'true' ELSE 'false' END)",
  tax_rule: "json(s.tax_rule_json)",
  bill_discount: "json(s.bill_discount_json)",
  bill_discount_amount_minor: `CASE WHEN s.bill_discount_json IS NOT NULL THEN
    s.discount_minor - COALESCE((SELECT SUM(l.discount_minor) FROM sale_products l
      WHERE l.sale_id=s.id AND l.status<>'void'), 0) END`,
  reversed_by_sale_id: reversalId,
  receipt: "json(s.receipt_json)",
  booking: `json((SELECT json_object('id',b.id,'status',b.status,'arrival_date',b.arrival_date,
    'arrival_time',b.arrival_time,'guest_name',b.guest_name)
    FROM bookings b WHERE b.sale_id=s.id AND b.business_id=s.business_id AND b.branch_id=s.branch_id))`,
  lines: `json((SELECT json_group_array(${lineJson} ORDER BY l.line_number) FROM sale_products l WHERE l.sale_id=s.id AND l.status<>'void'))`,
  voided_lines: `json((SELECT json_group_array(${lineJson} ORDER BY l.ordered_at,l.rowid) FROM sale_products l WHERE l.sale_id=s.id AND l.status='void'))`,
  payments: `json((SELECT json_group_array(${paymentJson} ORDER BY p.line_number) FROM active_sale_payments p WHERE p.sale_id=s.id))`,
});
const resultOf = (id: string) => ({
  query: `SELECT ${saleJson} AS value FROM sales s WHERE s.id=?`,
  params: [id],
});

const saleStatuses = ["open", "submitted", "bill_requested", "paid", "cancelled"] as const;
export type Sale = {
  id: string;
  document_number: string | null;
  sale_type: string;
  delivery_company: string | null;
  status: typeof saleStatuses[number];
  revision: number;
  working_day_id: string | null;
  shift_id: string | null;
  reverses_sale_id: string | null;
  currency: PosCurrency;
  secondary_exchange_rate: string;
  tax_mode: string;
  tax_rate_bps: number;
  tax_rule_json: string | null;
  bill_discount_json: string | null;
  total_minor: number;
  tip_minor: number;
  currency_rounding_minor: number;
  currency_rounding_rule: string | null;
  table_id: string | null;
  table_code: string | null;
  table_label: string | null;
  additional_table_bill: number;
  guest_cover: number | null;
  customer_id: string;
  customer_name: string;
  note: string | null;
  business_date: string;
  receipt_json: string;
  split_root_id: string | null;
  split_rounding_minor: number;
};

function sumAmounts(lines: ReturnType<typeof saleLineTotals>[]) {
  return Object.fromEntries(
    amountColumns.map((column) => [column, lines.reduce((sum, line) => sum + line[column], 0)]),
  ) as ReturnType<typeof saleLineTotals>;
}

export type BillDiscount = ({ amount_minor: number } | { percent_bps: number }) & { note: string };

function saleDiscount(context: PosContext, value: unknown, existing: Sale | null) {
  const saved: BillDiscount | null = JSON.parse(existing?.bill_discount_json ?? "null");
  if (value === undefined) return { discount: saved, changed: false };
  let discount: BillDiscount | null = null;
  if (value !== null) {
    const input = object(value);
    const hasAmount = input.amount_minor != null;
    if (hasAmount === (input.percent_bps != null)) invalid("Choose a bill discount amount or percentage");
    const note = string(input.note, "bill discount note", 500);
    discount = hasAmount
      ? { amount_minor: integer(input.amount_minor, "bill discount amount", 1), note }
      : { percent_bps: integer(input.percent_bps, "bill discount percentage", 1, 10_000), note };
  }
  const changed = JSON.stringify(discount) !== JSON.stringify(saved);
  if (changed) requirePosPermission(context, "allow_discount_on_bill");
  return { discount, changed };
}

type BillDiscountLine = { allow_discount: number; discount_minor: number; discount_bps: number | null; subtotal_minor: number };

export function billDiscountBase(line: BillDiscountLine) {
  return line.allow_discount === 1 && line.discount_minor === 0 && line.discount_bps == null
    ? line.subtotal_minor : 0;
}

type PricedSaleLine = ReturnType<typeof saleLineTotals> & BillDiscountLine & { unit_price_minor: number; quantity: number };

export function discountedSaleAmounts(
  lines: PricedSaleLine[], discount: BillDiscount | null,
  mode: string, bps: number, rule: PosTaxRule | null,
) {
  const base = lines.reduce((sum, line) => sum + billDiscountBase(line), 0);
  if (!discount || !base) return sumAmounts(lines);
  const allocate = (numerator: bigint, denominator: bigint) =>
    Number((2n * numerator + denominator) / (2n * denominator));
  const amount = "amount_minor" in discount
    ? Math.min(discount.amount_minor, base)
    : allocate(BigInt(base) * BigInt(discount.percent_bps), 10000n);
  let netThroughLine = 0;
  let allocated = 0;
  return sumAmounts(lines.map(line => {
    const eligible = billDiscountBase(line);
    if (eligible === 0) return line;
    netThroughLine += eligible;
    const cumulative = allocate(BigInt(amount) * BigInt(netThroughLine), BigInt(base));
    const share = cumulative - allocated;
    allocated = cumulative;
    return share === 0 ? line : saleLineTotals(
      lineGross(line.unit_price_minor, line.quantity), mode, bps, rule, line.discount_minor + share,
    );
  }));
}

export function findSale(context: PosContext, id: string) {
  return sql(
    context.db,
    "SELECT * FROM sales WHERE id=? AND business_id=? AND profile_id=? AND origin='pos'",
    id,
    context.identity.business_id,
    context.profile.id,
  ).first<Sale>();
}

function checkSplitState(body: Record<string, unknown>, sale: Sale | null) {
  if (body.split_root_id !== undefined && body.split_root_id !== (sale?.split_root_id ?? null)) {
    conflict("The split bills changed. Sync the split before editing or paying.", "BILL_CHANGED");
  }
}

function validateBusinessDate(value: string) {
  const parsed = new Date(value + "T00:00:00Z");
  if (
    !/^\d{4}-\d{2}-\d{2}$/.test(value) ||
    !Number.isFinite(parsed.valueOf()) ||
    parsed.toISOString().slice(0, 10) !== value
  )
    invalid("Invalid business_date");
}

function billPostingDate(context: PosContext, input: unknown, operatingDate: string) {
  if (input == null) return operatingDate;
  const value = string(input, "posting_date", 10);
  validateBusinessDate(value);
  if (value.startsWith("0000-")) invalid("Invalid posting_date");
  if (context.config.cashier_shift_enabled && value !== operatingDate)
    conflict("Posting date follows the required cashier shift", "POSTING_DATE_LOCKED");
  return value;
}

const businessSaleSorts = {
  activity_at: "CASE WHEN s.status='paid' THEN COALESCE(s.settled_at,s.created_at) ELSE s.created_at END",
  created_at: "s.created_at",
  business_date: "s.business_date",
  total_minor: "s.total_minor",
  customer_name: "s.customer_name COLLATE NOCASE",
  document_number: "COALESCE(NULLIF(s.document_number,''),s.id) COLLATE NOCASE",
} as const;

export async function readBusinessSaleFilterOptions(db: D1Database, businessId: string) {
  const [customers,tables,branches,profiles,saleTypes,paymentTypes] = await db.batch([
    sql(db, `WITH history AS (
      SELECT customer_id,customer_name,row_number() OVER (PARTITION BY customer_id ORDER BY created_at DESC,id DESC) AS position
      FROM sales s WHERE s.business_id=?1
        AND NOT EXISTS (SELECT 1 FROM pos_customers c WHERE c.business_id=?1 AND c.id=s.customer_id)
    ) SELECT id,name FROM pos_customers WHERE business_id=?1
    UNION ALL SELECT customer_id AS id,customer_name AS name FROM history WHERE position=1
    ORDER BY name COLLATE NOCASE,id`,businessId),
    sql(db, `WITH history AS (
      SELECT s.table_id,s.table_code,s.table_label,b.name AS branch_name,
        row_number() OVER (PARTITION BY s.table_id ORDER BY s.created_at DESC,s.id DESC) AS position
      FROM sales s JOIN branches b ON b.business_id=s.business_id AND b.id=s.branch_id
      WHERE s.business_id=?1 AND s.table_id IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM restaurant_tables t WHERE t.business_id=?1 AND t.id=s.table_id)
    ) SELECT t.id,t.code,t.label,b.name AS branch_name FROM restaurant_tables t
      JOIN branches b ON b.business_id=t.business_id AND b.id=t.branch_id WHERE t.business_id=?1
    UNION ALL SELECT table_id AS id,table_code AS code,table_label AS label,branch_name FROM history WHERE position=1
    ORDER BY branch_name COLLATE NOCASE,code COLLATE NOCASE,id`,businessId),
    sql(db, "SELECT id,name FROM branches WHERE business_id=? ORDER BY name,id", businessId),
    sql(db, "SELECT id,name,branch_id FROM pos_profiles WHERE business_id=? ORDER BY name,id", businessId),
    sql(db, `SELECT json_extract(item.value,'$.code') AS id,json_extract(item.value,'$.name') AS name
      FROM businesses b,json_each(b.selling_settings_json,'$.sale_types') item WHERE b.id=? ORDER BY json_extract(item.value,'$.sort_order')`, businessId),
    sql(db, `WITH history AS (
      SELECT p.payment_type_id,p.payment_type_name,p.currency,
        row_number() OVER (PARTITION BY p.payment_type_id ORDER BY COALESCE(s.settled_at,s.created_at) DESC,p.id DESC) AS position
      FROM active_sale_payments p JOIN sales s ON s.id=p.sale_id
      WHERE s.business_id=?1 AND p.entry_type<>'change'
        AND NOT EXISTS (SELECT 1 FROM pos_payment_types t WHERE t.business_id=?1 AND t.id=p.payment_type_id)
    ) SELECT id,name,currency FROM pos_payment_types WHERE business_id=?1
    UNION ALL SELECT payment_type_id AS id,payment_type_name AS name,currency FROM history WHERE position=1
    ORDER BY name COLLATE NOCASE,id`, businessId),
  ]);
  return respond({customers:customers.results,tables:tables.results,branches:branches.results,profiles:profiles.results,sale_types:saleTypes.results,payment_types:paymentTypes.results});
}

export async function readBusinessSales(db: D1Database, url: URL, businessId: string) {
  const filters = ["s.business_id=?"];
  const values: unknown[] = [businessId];
  const params = url.searchParams;
  const saleScope = choice(params.get("scope") ?? "all", "scope", ["all", "pending"] as const);
  if (saleScope === "pending") {
    // SQLite can use the pending-bills partial index when the predicate matches its definition.
    filters.push("s.status IN (" + pendingSaleStatuses.map(status => `'${status}'`).join(",") + ")");
  }
  const status = params.get("status");
  const saleType = params.get("sale_type");
  const createdSource = params.get("created_source");
  if (createdSource !== null) {
    choice(createdSource, "created_source", ["pos", "admin"] as const);
    filters.push("s.created_source=?"); values.push(createdSource);
  }
  if (saleType !== null) { recordId(saleType,"sale_type"); filters.push("s.sale_type=?"); values.push(saleType); }
  const date = params.get("business_date");
  const from = params.get("business_date_from"), to = params.get("business_date_to");
  if (date !== null && (from !== null || to !== null)) invalid("Use business_date or a date range, not both");
  if (status !== null) {
    choice(status, "status", saleStatuses);
    filters.push("s.status=?");values.push(status);
  }
  if (date !== null) {validateBusinessDate(date);filters.push("s.business_date=?");values.push(date);}
  if (from !== null) {validateBusinessDate(from);filters.push("s.business_date>=?");values.push(from);}
  if (to !== null) {validateBusinessDate(to);filters.push("s.business_date<=?");values.push(to);}
  if (from !== null && to !== null && from>to) invalid("The start date must be on or before the end date");
  for (const field of ["customer_id","table_id","branch_id","profile_id"] as const) {
    const value=params.get(field);
    // Cleared optional filters (including the route's explicit All branches
    // value) are unrestricted within the caller's existing tenant/branch scope.
    if(value!==null && value!==""){recordId(value,field);filters.push(`s.${field}=?`);values.push(value);}
  }
  const paymentType = params.get("payment_type_id");
  if (paymentType !== null) {
    recordId(paymentType,"payment_type_id");
    // Match actual active payment entries. Change-only and invalidated payments
    // from a reopened bill do not make that sale match a payment type.
    filters.push("EXISTS (SELECT 1 FROM active_sale_payments sp WHERE sp.sale_id=s.id AND sp.payment_type_id=? AND sp.entry_type<>'change')");
    values.push(paymentType);
  }
  const query=(params.get("query")??"").trim();
  if(query.length>120)invalid("Search must be 120 characters or less");
  if(query){

    filters.push(`instr(lower(COALESCE(s.document_number,'')||' '||
      COALESCE(json_extract(s.receipt_json,'$.offline_document_number'),'')||' '||s.id||' '||s.customer_name||' '||
      COALESCE(s.table_code,'')||' '||COALESCE(s.table_label,'')||' '||COALESCE(p.name,'')||' '||b.name),lower(?))>0`);
    values.push(query);
  }
  const sort=choice(params.get("sort_by")??"created_at","sort_by",Object.keys(businessSaleSorts) as (keyof typeof businessSaleSorts)[]);
  const direction=choice(params.get("sort_direction")??"desc","sort_direction",["asc","desc"] as const).toUpperCase();
  const {page,limit,offset}=pagination(url);
  const names=`LEFT JOIN pos_profiles p ON p.id=s.profile_id AND p.business_id=s.business_id
    JOIN branches b ON b.id=s.branch_id AND b.business_id=s.business_id`;
  const pending = saleScope === "pending";
  const scope=`FROM sales s ${pending ? "INDEXED BY idx_pos_open_bill_branch" : ""} ${query ? names : ""} WHERE ${filters.join(" AND ")}`;
  const order=`${businessSaleSorts[sort]} ${direction},s.id ${direction}`;
  const branch = params.get("branch_id") ?? "";
  // Maintained totals are shared across users. Restricted users must count
  // through their scoped sales view, including when All branches is selected.
  const onlyBranchAndScope = !branchScopeKey(db) && filters.length === 1 + Number(pending) + Number(Boolean(branch));
  const countKey = [businessId, branch, pending ? "pending" : "sales"];
  const readCount = "SELECT total FROM selling_list_counts WHERE business_id=? AND branch_scope=? AND kind=?";
  // Initialize a frequently used total inside the same transaction as the page.
  // Later sale writes maintain that total, including moves and checkouts.
  const directCount = sql(db,`SELECT COUNT(*) AS total ${scope}`, ...values);
  const countQueries = onlyBranchAndScope ? [
    sql(db, `INSERT OR IGNORE INTO selling_list_counts(business_id,branch_scope,kind,total)
      SELECT ?,?,?,(SELECT COUNT(*) ${scope}) WHERE NOT EXISTS (${readCount})
      AND (?='' OR EXISTS(SELECT 1 FROM branches WHERE business_id=? AND id=?))`,
      ...countKey, ...values, ...countKey, branch, businessId, branch),
    sql(db, readCount, ...countKey),
  ] : [directCount];
  const pageQuery = sql(db,`WITH page_ids AS MATERIALIZED (SELECT s.id ${scope} ORDER BY ${order} LIMIT ? OFFSET ?),
      page AS MATERIALIZED (SELECT s.id,${salePaidMinorSql()} AS paid_minor FROM page_ids CROSS JOIN sales s ON s.id=page_ids.id)
      SELECT s.id,s.sale_type,s.delivery_company,${deliveryCompanyNameSql()} AS delivery_company_name,${saleTypeNameSql()} AS sale_type_name,
      s.document_number,s.business_date,s.created_at,s.updated_at,s.settled_at,s.customer_id,s.customer_name,s.table_id,s.table_code,s.table_label,s.status,s.origin,s.created_source,${salePaymentFieldsSql("s","page.paid_minor")},
      s.currency,s.subtotal_minor,s.discount_minor,s.tax_1_amount,s.tax_2_amount,s.tax_3_amount,s.tax_mode,s.tax_rate_bps,
      s.guest_cover,s.note,s.reason,
      (SELECT w.document_number FROM working_days w WHERE w.id=s.working_day_id AND w.business_id=s.business_id) AS working_day_number,
      (SELECT h.document_number FROM cashier_shifts h WHERE h.id=s.shift_id AND h.business_id=s.business_id) AS cashier_shift_number,
      COALESCE((SELECT u.display_name FROM users u JOIN memberships m ON m.user_id=u.id AND m.business_id=s.business_id WHERE u.id=s.created_by),s.created_by) AS created_by_name,
      COALESCE((SELECT u.display_name FROM users u JOIN memberships m ON m.user_id=u.id AND m.business_id=s.business_id WHERE u.id=s.settled_by),s.settled_by) AS settled_by_name,
      s.total_minor,s.total_amount,s.total_tax_amount,s.tip_minor,s.currency_rounding_minor,s.currency_rounding_rule,s.reverses_sale_id,${reversalId} AS reversed_by_sale_id,
      b.name AS branch_name,p.name AS profile_name FROM page CROSS JOIN sales s ON s.id=page.id ${names}
      ORDER BY ${order}`,...values,limit,offset);
  const [rows,...counts] = await db.batch<Record<string, unknown>>([pageQuery, ...countQueries]).catch(error => {
    if (!onlyBranchAndScope || !/no such table: (?:main\.)?selling_list_counts\b/i.test(String(error))) throw error;
    return db.batch<Record<string, unknown>>([pageQuery, directCount]);
  });
  const total=Number(counts[counts.length - 1].results[0]?.total ?? 0);
  return respond({sales:rows.results,page,page_size:limit,total,has_more:offset+rows.results.length<total});
}

export async function readBusinessSaleDetail(
  db: D1Database,
  businessId: string,
  id: string,
) {
  recordId(id, "sale_id");
  const selected = salesColumns
    .split(/\s+/)
    .filter(Boolean)
    .map((column) => "s." + column)
    .join(",");
  const memberName = (user: string) =>
    "(SELECT u.display_name FROM users u JOIN memberships m ON m.user_id=u.id AND m.business_id=s.business_id WHERE u.id=" +
    user +
    ")";
  const [sales, lines, payments, reopens, related, commissions] = await db.batch<
    Record<string, unknown>
  >([
    sql(
      db,
      `SELECT ${selected},s.origin,s.created_source,s.document_series_id,s.activity_json,${salePaymentFieldsSql()},b.name AS branch_name,p.name AS profile_name,z.timezone,
      ${saleTypeNameSql()} AS sale_type_name,${deliveryCompanyNameSql()} AS delivery_company_name,
      (SELECT w.document_number FROM working_days w WHERE w.id=s.working_day_id AND w.business_id=s.business_id) AS working_day_number,
      (SELECT h.document_number FROM cashier_shifts h WHERE h.id=s.shift_id AND h.business_id=s.business_id) AS cashier_shift_number,
      (SELECT g.name FROM restaurant_tables t JOIN table_groups g ON g.id=t.group_id AND g.business_id=t.business_id
        WHERE t.id=s.table_id AND t.business_id=s.business_id AND t.branch_id=s.branch_id) AS table_group_name,
      COALESCE(NULLIF(json_extract(s.receipt_json,'$.created_by_name'),''),${memberName("s.created_by")},s.created_by) AS created_by_name,
      COALESCE(NULLIF(json_extract(s.receipt_json,'$.closed_by_name'),''),${memberName("s.settled_by")},s.settled_by) AS settled_by_name,
      COALESCE(${memberName("s.updated_by")},s.updated_by) AS updated_by_name,
      ${reversalId} AS reversed_by_sale_id,
      json_extract(s.tax_rule_json,'$.tax_1_name') AS tax_1_name,json_extract(s.tax_rule_json,'$.tax_2_name') AS tax_2_name,
      json_extract(s.tax_rule_json,'$.tax_3_name') AS tax_3_name,
      json_extract(s.bill_discount_json,'$.note') AS bill_discount_note,
      CASE WHEN s.bill_discount_json IS NOT NULL THEN s.discount_minor-COALESCE((SELECT SUM(l.discount_minor)
        FROM sale_products l WHERE l.sale_id=s.id AND l.status<>'void'),0) ELSE 0 END AS bill_discount_amount_minor
      FROM sales s JOIN branches b ON b.id=s.branch_id AND b.business_id=s.business_id
      LEFT JOIN pos_profiles p ON p.id=s.profile_id AND p.business_id=s.business_id JOIN businesses z ON z.id=s.business_id
      WHERE s.business_id=? AND s.id=?`,
      businessId,
      id,
    ),
    sql(
      db,
      `SELECT l.id,l.line_key,l.order_session,l.line_number,l.product_id,l.product_code,l.product_name,l.portion_name,l.category_name,l.revenue_group,
      l.price_list_id,(SELECT name FROM price_lists x WHERE x.id=l.price_list_id AND x.business_id=s.business_id) AS price_list_name,
      l.quantity,l.unit,l.unit_price_minor,l.subtotal_minor,l.discount_minor,l.tax_minor,l.total_minor,l.modifiers_json,l.status,l.note,l.service_duration_min,
      l.is_free,l.free_reason,l.price_change_reason,l.discount_note,l.discount_bps,l.void_reason,l.ordered_at,l.ordered_by_name
      FROM sale_products l JOIN sales s ON s.id=l.sale_id WHERE s.business_id=? AND s.id=? ORDER BY l.line_number,l.id`,
      businessId,
      id,
    ),
    sql(
      db,
      `SELECT p.id,p.payment_type_id,p.payment_type_name,p.payment_kind,p.currency,p.entry_type,p.amount_minor,p.reference,p.payment_date,p.cancelled_at_revision
      FROM sale_payments p JOIN sales s ON s.id=p.sale_id WHERE s.business_id=? AND s.id=? ORDER BY p.line_number,p.id`,
      businessId,
      id,
    ),
    sql(
      db,
      `SELECT r.paid_revision,r.reopened_at,r.reason,
      COALESCE(${memberName("r.reopened_by")},r.reopened_by) AS reopened_by_name
      FROM pos_sale_reopens r JOIN sales s ON s.id=r.sale_id WHERE s.business_id=? AND s.id=? ORDER BY r.reopened_at DESC,r.paid_revision DESC`,
      businessId,
      id,
    ),
    sql(
      db,
      `SELECT r.id,r.document_number,CASE WHEN r.id=s.reverses_sale_id THEN 'original'
      WHEN r.reverses_sale_id=s.id THEN 'reversal' ELSE 'split' END AS relationship
      FROM sales s JOIN sales r ON r.business_id=s.business_id AND r.id<>s.id
      AND (r.id=s.reverses_sale_id OR r.reverses_sale_id=s.id OR r.id=s.split_root_id OR r.split_root_id=s.id)
      WHERE s.business_id=? AND s.id=? ORDER BY r.created_at,r.id`,
      businessId,
      id,
    ),
    sql(
      db,
      `SELECT c.sale_product_id,c.employee_id,e.employee_name,c.rate_type,c.rate_minor AS rate,c.duration_min
      FROM sales s JOIN sale_products l ON l.sale_id=s.id
      JOIN sale_product_commission c ON c.sale_product_id=l.id AND c.business_id=s.business_id AND c.branch_id=s.branch_id
      LEFT JOIN employee e ON e.business_id=c.business_id AND e.id=c.employee_id
      WHERE s.business_id=? AND s.id=?
      ORDER BY c.sale_product_id,c.employee_id,CASE c.rate_type WHEN 'standard_rate' THEN 0 ELSE 1 END`,
      businessId,
      id,
    ),
  ]);
  const sale = sales.results[0];
  if (!sale) missing("Sale");
  const activity = readSaleActivity(String(sale.activity_json || "{}"));
  delete sale.activity_json;
  sale.activity = activity;
  const assignmentsByLine = new Map<string, Record<string, unknown>[]>();
  for (const { sale_product_id, ...commission } of commissions.results) {
    const key = String(sale_product_id);
    const rows = assignmentsByLine.get(key) ?? [];
    rows.push(commission);
    assignmentsByLine.set(key, rows);
  }
  const normalizedLines: Record<string, unknown>[] = lines.results.map(
    ({ modifiers_json, ...line }) => {
      const modifiers: unknown = JSON.parse(String(modifiers_json));
      return {
        ...line,
        commissions: assignmentsByLine.get(String(line.id)) ?? [],
        modifiers: Array.isArray(modifiers)
          ? modifiers.filter((value) => value && typeof value === "object")
          : [],
      };
    },
  );
  return respond({
    ...(await duplicateSaleDocuments(db, businessId, String(sale.document_number ?? ""), id)),
    sale,
    lines: normalizedLines.filter((line) => line.status !== "void"),
    voided_lines: normalizedLines.filter((line) => line.status === "void"),
    payments: payments.results.filter(
      (payment) => payment.cancelled_at_revision == null,
    ),
    previous_payments: payments.results.filter(
      (payment) => payment.cancelled_at_revision != null,
    ),
    reopens: reopens.results,
    related_sales: related.results,
  });
}

export async function readSellingOverview(db: D1Database, businessId: string, date: string, branchId?: string) {
  const { results } = await sql(db, `
    SELECT currency,
      COUNT(CASE WHEN status='paid' AND reverses_sale_id IS NULL THEN 1 END) AS completed_count,
      COUNT(CASE WHEN status IN ('open','submitted','bill_requested') THEN 1 END) AS open_count,
      SUM(CASE WHEN status='paid' THEN total_minor ELSE 0 END) AS net_minor
    FROM sales WHERE business_id=? AND (status IN ('open','submitted','bill_requested') OR (status='paid' AND business_date=?)) AND (? IS NULL OR branch_id=?)
    GROUP BY currency ORDER BY currency
  `, businessId, date, branchId ?? null, branchId ?? null).all();
  return respond({ business_date: date, currencies: results });
}

export async function readStoreBookingDrafts(context: PosContext, url: URL) {
  const { db, identity, profile } = context;
  const cursor = url.searchParams.get("after");
  const after = cursor == null ? "" : recordId(cursor, "after");
  const limit = 25;
  const { results } = await sql(db, `SELECT s.id,${saleJson} AS value FROM sales s
    JOIN pos_store_authorities a ON a.business_id=s.business_id AND a.branch_id=s.branch_id
    WHERE s.business_id=? AND s.branch_id=? AND s.profile_id=? AND s.origin='pos' AND s.status='open'
      AND json_extract(s.receipt_json,'$.store_booking_epoch')=a.epoch
      AND s.id>? ORDER BY s.id LIMIT ?`,
    identity.business_id, profile.branch_id, profile.id, after, limit + 1,
  ).all<{ id: string; value: string }>();
  const page = results.slice(0, limit);
  return respond({
    sales: page.map(row => JSON.parse(row.value)),
    next_id: results.length > limit ? page.at(-1)!.id : null,
  });
}

export async function readSales(context: PosContext, url: URL, id?: string) {
  const { db, identity, profile } = context;
  if (id) {
    const result = resultOf(id);
    const row = await sql(
      db,
      result.query + " AND s.business_id=? AND s.profile_id=? AND s.origin='pos'",
      id,
      identity.business_id,
      profile.id,
    ).first<string>("value");
    if (!row) missing("Sale");
    return respond(JSON.parse(row));
  }
  if (url.searchParams.has("history")) {
    if (url.searchParams.get("history") !== "active" ||
        ["status", "business_date", "table_id", "shift_id", "working_day_id", "sale_type"]
          .some((field) => url.searchParams.has(field))) {
      invalid("Use history=active without other sales filters");
    }
    return readActiveSales(context, url);
  }
  const filters = ["s.business_id=?", "s.profile_id=?", "s.origin='pos'"];
  const values: unknown[] = [identity.business_id, profile.id];
  for (const field of [
    "status",
    "business_date",
    "table_id",
    "shift_id",
    "working_day_id",
    "sale_type",
  ]) {
    const value = url.searchParams.get(field);
    if (value === null) continue;
    if (field === "status")
      choice(value, "status", saleStatuses);
    else if (field === "business_date") validateBusinessDate(value);
    else recordId(value, field);
    filters.push(`s.${field}=?`);
    values.push(value);
  }
  const columns = salesColumns
    .split(/\s+/)
    .map((column) => "s." + column)
    .join(",");
  return respond(
    await pageOf(
      db,
      url,
      "sales",
      `SELECT ${columns},${actorNameColumns},${deliveryCompanyNameSql()} AS delivery_company_name,${saleTypeNameSql()} AS sale_type_name,${reversalId} AS reversed_by_sale_id
    FROM sales s WHERE ${filters.join(" AND ")} ORDER BY s.created_at DESC,s.id DESC`,
      values,
    ),
  );
}

async function readActiveSales(context: PosContext, url: URL) {
  const { db, profile, identity, config } = context;
  const { working_day: day, cashier_shift: shift } = await currentOperations(context);
  const kind = config.cashier_shift_enabled ? "shift"
    : config.working_day_enabled ? "working_day" : "business_date";
  const period = kind === "shift" ? shift
    : kind === "working_day" ? day : null;
  const scopeId = kind === "business_date" ? context.localDate : period?.id;
  const start = kind === "business_date" ? context.localDateStart : period?.opened_at;
  const activeScope = typeof scopeId === "string" && typeof start === "string" &&
    (kind !== "shift" || (shift?.working_day_id ?? null) === (day?.id ?? null)) &&
    (!config.working_day_enabled || day)
    ? { profile_id: profile.id, kind, id: scopeId, opened_at: start }
    : null;
  const paidScope = kind === "shift" ? "shift_id"
    : kind === "working_day" ? "working_day_id" : "business_date";
  const paidIndex = kind === "shift" ? "idx_pos_sale_shift"
    : kind === "working_day" ? "idx_register_paid_working_day" : "idx_pos_sale_history";
  const columns = salesColumns.split(/\s+/).map((column) => "s." + column).join(",");
  const from = url.searchParams.get("history_from");
  const to = url.searchParams.get("history_to");
  const ranged = from !== null || to !== null;
  if (ranged) {
    if (!from || !to || from > to) invalid("Invalid business date range");
    validateBusinessDate(from!);
    validateBusinessDate(to!);
  }
  const shiftSearch = url.searchParams.get("history_shift")?.trim();
  const daySearch = url.searchParams.get("history_day")?.trim();
  const clauses: string[] = [];
  const bindings: unknown[] = [];
  if (ranged) {
    clauses.push("s.business_date BETWEEN ? AND ?");
    bindings.push(from, to);
  }
  for (const [term, column, table] of [
    [shiftSearch, "shift_id", "cashier_shifts"],
    [daySearch, "working_day_id", "working_days"],
  ] as const) {
    if (!term) continue;
    if (term.length > 120) invalid("Invalid period number");
    clauses.push(`(instr(lower(s.${column}),lower(?))>0 OR s.${column} IN
      (SELECT p.id FROM ${table} p WHERE p.business_id=? AND instr(lower(p.document_number),lower(?))>0))`);
    bindings.push(term, identity.business_id, term);
  }
  // Explicit date/period filters can read finalized activity without an open shift.
  const archived = activeScope == null && clauses.length > 0;
  const scope = archived
    ? { profile_id: profile.id, kind: "archive", id: profile.id }
    : activeScope;
  // Match each live status with its own index. A single OR over all statuses
  // otherwise walks the register's archived sales on every history refresh.
  const profileScope = "business_id=?1 AND profile_id=?2 AND origin='pos'";
  const periodFilter = clauses.length
    ? [...clauses, ...(archived ? ["s.status IN ('paid','cancelled')"] : [])].join(" AND ")
    : `s.rowid IN (
        SELECT rowid FROM sales INDEXED BY idx_register_pending_sales WHERE ${profileScope} AND status IN ('open','submitted','bill_requested')
        UNION ALL SELECT rowid FROM sales INDEXED BY ${paidIndex} WHERE ${profileScope} AND status='paid' AND ${paidScope}=?4
        UNION ALL SELECT rowid FROM sales INDEXED BY idx_register_cancelled_sales WHERE ${profileScope} AND status='cancelled'
          AND julianday(updated_at) BETWEEN julianday(?5) AND julianday(?6))`;
  const periodValues = clauses.length ? bindings : [activeScope?.id ?? null, activeScope?.opened_at ?? null, context.now];
  const requestedIds = url.searchParams.get("history_ids")?.split(",") ?? [];
  if (requestedIds.length > 20) invalid("Request up to 20 sales");
  for (const id of requestedIds) recordId(id, "history_id");
  const idFilter = requestedIds.length ? ` AND s.id IN (${requestedIds.map(() => "?").join(",")})` : "";
  // The live candidate rowids are already tenant/profile scoped. Repeating
  // those filters outside the subquery makes SQLite range-scan the archive.
  const outerScope = clauses.length ? "s.business_id=?1 AND s.profile_id=?2 AND s.origin='pos' AND " : "";
  const where = `FROM sales s WHERE ${outerScope}?3 IS NOT NULL AND ${periodFilter}${idFilter}`;
  const args = [identity.business_id, profile.id, scope?.id ?? null, ...periodValues, ...requestedIds];
  const historyFields = `${deliveryCompanyNameSql()} AS delivery_company_name,${saleTypeNameSql()} AS sale_type_name,
      (SELECT h.document_number FROM cashier_shifts h WHERE h.id=s.shift_id AND h.business_id=s.business_id) AS shift_number,
      (SELECT d.document_number FROM working_days d WHERE d.id=s.working_day_id AND d.business_id=s.business_id) AS working_day_number,
      (SELECT g.name FROM restaurant_tables t JOIN table_groups g ON g.id=t.group_id AND g.business_id=t.business_id
        WHERE t.id=s.table_id AND t.business_id=s.business_id) AS table_group_name,
      (SELECT json_group_array(DISTINCT p.payment_type_name) FROM active_sale_payments p WHERE p.sale_id=s.id AND p.entry_type<>'change') AS history_payment_names`;
  const page = await pageOf(db, url, "sales", `
    SELECT ${columns},${actorNameColumns},${historyFields},${reversalId} AS reversed_by_sale_id,
      (SELECT COALESCE(SUM(l.quantity),0) FROM sale_products l WHERE l.sale_id=s.id AND l.status<>'void') AS item_quantity
    ${where}
    ORDER BY CASE s.status WHEN 'paid' THEN COALESCE(s.settled_at,s.created_at)
      ELSE s.updated_at END DESC,s.id DESC
  `, args);
  // Compact identifiers and totals allow the till to reconcile its outbox and show
  // exact status counts while loading the richer history rows one page at a time.
  const overview = page.has_more && page.page === 1 && url.searchParams.get("overview") === "1"
    ? (await sql(db, `SELECT s.id,s.revision,s.document_number,s.status,s.currency,s.total_minor,s.reverses_sale_id,s.created_at,
        s.settled_at,s.updated_at,s.business_date,s.working_day_id,s.shift_id,s.table_id,s.table_label,s.table_code,
        s.sale_type,s.delivery_company,s.customer_id,s.customer_name,${historyFields}
        ${where}`, ...args).all()).results : undefined;
  return respond({ ...page, history_scope: scope, history_overview: overview, history_ids: requestedIds.length ? requestedIds : undefined, history_filters: Object.fromEntries(
    [...url.searchParams].filter(([key]) => ["history_from","history_to","history_shift","history_day"].includes(key))) });
}

async function chooseTable(
  context: PosContext,
  input: unknown,
  previous: Sale | null,
  requireTable = false,
) {
  const tableId =
    input === undefined
      ? (previous?.table_id ?? null)
      : input === null
        ? null
        : recordId(input, "table_id");
  if (!tableId) {
    if (requireTable)
      invalid("This sale type requires a table");
    return { id: null, code: null, label: null, check: false as const };
  }
  if (context.config.table_mode === "disabled")
    invalid("Tables are disabled on this profile");
  if (tableId === previous?.table_id)
    return {
      id: tableId,
      code: previous.table_code,
      label: previous.table_label,
      check: false as const,
    };
  const row = await sql(
    context.db,
    `SELECT t.id,t.code,t.label,t.group_id FROM restaurant_tables t JOIN table_groups g
    ON g.id=t.group_id AND g.business_id=t.business_id AND g.branch_id=t.branch_id
    WHERE t.business_id=?1 AND t.branch_id=?2 AND t.id=?3 AND t.is_active=1 AND g.is_active=1
      AND (?4 IS NULL OR g.id IN (SELECT value FROM json_each(?4)))`,
    context.identity.business_id,
    context.profile.branch_id,
    tableId,
    context.config.table_group_ids ? JSON.stringify(context.config.table_group_ids) : null,
  ).first<{ id: string; code: string; label: string; group_id: string }>();
  if (!row) missing("Table");
  return { ...row, check: true as const };
}

async function chooseCustomer(
  context: PosContext,
  input: unknown,
  previous: Sale | null,
) {
  if (input === undefined && previous)
    return { id: previous.customer_id, name: previous.customer_name };
  const id =
    input == null
      ? context.config.default_customer_id
      : recordId(input, "customer_id");
  const customer = await sql(
    context.db,
    "SELECT id,name FROM pos_customers WHERE business_id=? AND id=?",
    context.identity.business_id,
    id,
  ).first<{ id: string; name: string }>();
  if (!customer) missing("Customer");
  return customer;
}

export function openSaleGuard(guard: Guard, sale: Sale, revision: number): Guard {
  return {
    ...guard,
    query: `${guard.query} AND EXISTS (SELECT 1 FROM sales WHERE id=? AND status IN ('open','submitted','bill_requested') AND revision=?)`,
    params: [...guard.params, sale.id, revision],
  };
}

function assertRevision(sale: Sale, body: Record<string, unknown>, allowRequested = false) {
  const revision = integer(body.revision, "revision", 1);
  if (sale.status !== "open" && sale.status !== "submitted" && !(allowRequested && sale.status === "bill_requested"))
    conflict("This bill is no longer open", "BILL_CLOSED");
  if (revision !== sale.revision)
    conflict("Refresh the bill and use its current revision", "BILL_CHANGED");
  return revision;
}

export function assertExpectedContext(
  body: Record<string, unknown>,
  operating: Awaited<ReturnType<typeof operatingContext>>,
) {
  if (body.expected_context === undefined) return;
  const expected = object(body.expected_context);
  const date = string(expected.business_date, "business_date", 10);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) invalid("Invalid business date");
  const day =
    expected.working_day_id === null
      ? null
      : recordId(expected.working_day_id, "working_day_id");
  const shift =
    expected.shift_id === null ? null : recordId(expected.shift_id, "shift_id");
  if (
    date !== operating.businessDate ||
    day !== (operating.day?.id ?? null) ||
    shift !== (operating.shift?.id ?? null)
  ) {
    conflict(
      "The expected working day or cashier shift has changed",
      "SALE_CONTEXT_CHANGED",
    );
  }
}

export function useSubmittedBusinessDate(
  body: Record<string, unknown>,
  operating: Awaited<ReturnType<typeof operatingContext>>,
) {
  if (operating.day || operating.shift || body.expected_context === undefined) return;
  const date = string(object(body.expected_context).business_date, "business_date", 10);
  validateBusinessDate(date);
  if (date <= operating.businessDate) operating.businessDate = date;
}

async function tableMerge(
  context: PosContext,
  body: Record<string, unknown>,
  targetId: string,
  targetTable: string | null,
  workingDay: string | null,
) {
  if (body.merge_bill !== true || !targetTable || body.move_table === true)
    invalid("Select a destination table bill to merge");
  if (body.merge_source_id == null) return null;
  const sourceId = recordId(body.merge_source_id, "merge_source_id");
  if (sourceId === targetId)
    conflict("Cannot merge a bill into itself", "MERGE_SAME_BILL");
  const source = await findSale(context, sourceId);
  if (!source || source.working_day_id !== workingDay ||
      !["open", "submitted", "bill_requested"].includes(source.status)) {
    conflict("The original bill is no longer available to merge", "BILL_CHANGED");
  }
  if (body.merge_source_revision !== undefined &&
      integer(body.merge_source_revision, "source revision", 1) !== source.revision)
    conflict("The source bill changed on another register", "BILL_CHANGED");
  if (source.status === "bill_requested")
    requirePosPermission(context, "allow_cancel_print_bill");
  const keys = object(body.merge_line_keys ?? {});
  if (Object.keys(keys).length > 60) invalid("Too many merged line keys");
  const replacements = new Map(Object.entries(keys).map(([next, old]) => [
    recordId(old, "original line key"), recordId(next, "merged line key"),
  ]));
  const { results } = await sql(context.db,
    savedOrderLinesSql,
    source.id).all<Record<string, unknown>>();
  const lines = results.filter(line => replacements.has(String(line.line_key))).map(line => ({
    ...line,
    line_key: replacements.get(String(line.line_key)) ?? line.line_key,
    modifiers: JSON.parse(String(line.modifiers)),
  }));
  return { source, lines };
}

function voidMergedSource(context: PosContext, guard: Guard, source: Sale, targetId: string) {
  guard.query += " AND EXISTS (SELECT 1 FROM sales WHERE id=? AND status=? AND revision=?)";
  guard.params.push(source.id, source.status, source.revision);
  return sql(context.db,
    "UPDATE sales SET status='cancelled',reason=?,revision=revision+1,updated_at=?,updated_by=? WHERE id=?",
    `Merge bill into ${targetId}`, context.now, context.identity.user_id, source.id);
}

async function moveRequestedTable(
  context: PosContext,
  command: Command,
  sale: Sale,
  additional: boolean,
) {
  const body = command.body;
  if (body.request_bill !== true || body.merge_bill === true)
    invalid("Move a requested bill without changing its status");
  const operating = await operatingContext(context);
  if (!context.storeImport) useSubmittedBusinessDate(body, operating);
  assertExpectedContext(body, operating);
  if ((operating.day?.id ?? null) !== sale.working_day_id)
    conflict("The bill belongs to a different working day", "BILL_WORKING_DAY_CHANGED");
  const expected = integer(body.expected_total_minor ?? body.total_minor, "expected total", 0);
  if (expected !== sale.total_minor) conflict("Refresh the saved bill", "BILL_CHANGED");
  const table = await chooseTable(context, body.table_id, sale);
  if (table.id == null || table.id === sale.table_id)
    invalid("Select another table");
  const guard = openSaleGuard(openGuard(operating.day, operating.shift), sale, sale.revision);
  return command.commit(200, guard, [sql(context.db,
    `UPDATE sales SET table_id=?,table_code=?,table_label=?,additional_table_bill=?,
       receipt_json=json_set(receipt_json,'$.table_label',?),revision=revision+1,updated_at=?,updated_by=?
     WHERE id=?`,
    table.id, table.code, table.label, Number(additional), table.label,
    context.now, context.identity.user_id, sale.id)], resultOf(sale.id));
}

// Append to the original online order without re-quoting or replacing its saved items.
export async function appendOrderItems(env: Env, deps: PosDependencies, context: PosContext, command: Command, id: string, edit = false) {
  const sale = await findSale(context, id);
  if (!sale) missing("Sale");
  const revision = assertRevision(sale, command.body);
  const operating = await operatingContext(context);
  assertExpectedContext(command.body, operating);
  // Unpaid bills carry between shifts; the command must still target the
  // active operating context and the bill's original working day.
  if (sale.working_day_id !== (operating.day?.id ?? null))
    conflict("The working day changed", "SALE_CONTEXT_CHANGED");
  if (sale.currency !== context.identity.currency) conflict("The bill currency changed", "CURRENCY_CHANGED");
  const rule = JSON.parse(sale.tax_rule_json ?? "null") as PosTaxRule | null;
  const voids = new Map<string, string>();
  if (edit) {
    for (const raw of list(command.body.voided_items, "voided_items", 60)) {
      const item = object(raw);
      const key = recordId(item.line_key, "line_key");
      if (voids.has(key)) invalid("Duplicate item");
      voids.set(key, string(item.reason, "reason", 250));
    }
  }
  const inputs = list(command.body.lines, "lines", 60);
  if (!inputs.length && !voids.size) invalid("Select an item to edit");
  const lines = inputs.length ? await saleLines(env, deps, context, inputs, sale.currency, sale.tax_mode, sale.tax_rate_bps, rule) : [];
  const saved = await sql(context.db, "SELECT * FROM sale_products WHERE sale_id=? AND status<>'void' ORDER BY line_number", id)
    .all<PricedSaleLine & { line_key: string }>();
  const remaining = saved.results.filter(row => !voids.has(row.line_key));
  if (saved.results.length - remaining.length !== voids.size) conflict("The order item changed", "BILL_CHANGED");
  if (remaining.length + lines.length > 60) invalid("A bill supports up to 60 items");
  const amounts = discountedSaleAmounts([...remaining, ...lines], JSON.parse(sale.bill_discount_json ?? "null"),
    sale.tax_mode, sale.tax_rate_bps, rule);
  amounts.total_minor = remaining.length || lines.length ? Math.max(0, amounts.total_minor + sale.split_rounding_minor) : 0;
  if (amounts.total_minor > MAX_AMOUNT) conflict("The bill exceeds the POS amount limit", "AMOUNT_LIMIT");
  const guard = openSaleGuard(openGuard(operating.day, operating.shift), sale, revision);
  if (lines.length) guardWorkingDaySales(context, operating.day, guard);
  guard.query += " AND EXISTS (SELECT 1 FROM businesses WHERE id=? AND menu_cache_version=?)";
  guard.params.push(context.identity.business_id, context.identity.catalog_version);
  return command.commit(200, guard, [
    ...Array.from(voids, ([key, reason]) => sql(context.db,
      "UPDATE sale_products SET status='void',void_reason=? WHERE sale_id=? AND line_key=? AND status<>'void'", reason, id, key)),
    ...(lines.length ? await writeOrderLines(context, guard, id, lines, { lines: inputs }, sale.tax_mode, sale.tax_rate_bps, rule, [], true) : []),
    sql(context.db, `UPDATE sales SET status='submitted',revision=revision+1,updated_at=?,updated_by=?,receipt_json=json_set(receipt_json,'$.last_item_edit_id',?),
      ${amountColumns.map(c => c + "=?").join(",")} WHERE id=?`, context.now, context.identity.user_id, command.key,
      ...amountColumns.map(c => amounts[c]), id),
    ...(lines.length ? startSubmittedServiceTimings(context, id) : []),
  ], resultOf(id));
}

// A till resuming a hosted order sends the full item list even for payment alone.
function matchesSubmittedLines(value: unknown, saved: Record<string, unknown>[]) {
  if (!Array.isArray(value) || !value.length || value.length !== saved.length) return false;
  return value.every((raw, index) => {
    const line = object(raw), original = saved[index];
    if (!line.line_key || line.line_key !== original.line_key ||
        line.product_id !== original.product_id || line.quantity !== original.quantity ||
        (line.portion_id ?? null) !== original.portion_id || line.price_list_id !== original.price_list_id ||
        (line.product_name != null && line.product_name !== original.product_name)) return false;
    for (const field of ["order_session","ordered_at","ordered_by","ordered_by_name"]) {
      if (line[field] != null && line[field] !== original[field]) return false;
    }
    const edits = saleLineEdits(line);
    if (!Object.entries(edits).every(([field, next]) => {
      if (field === "is_free") return next === Boolean(original.is_free);
      // With a percentage discount the server stores its calculated amount.
      if (field === "discount_minor" && edits.discount_bps != null && next === 0) return true;
      return next === original[field];
    })) return false;
    const modifiers = line.modifier_ids ?? [];
    const stored = original.modifiers as { id: string }[];
    return Array.isArray(modifiers) && modifiers.length === stored.length &&
      new Set(modifiers).size === modifiers.length && stored.every(modifier => modifiers.includes(modifier.id));
  });
}

export type BookingDraft = {
  body: Record<string, unknown>;
  guard: Guard;
  storeEpoch: string | null;
  customer?: { id: string; name: string; write: D1PreparedStatement };
  prices: { unit?: string; modifierPrices?: Map<string, number> }[];
  routing: Record<string, { allow_send_to_kitchen?: boolean; printers?: unknown[]; label_printers?: unknown[] }>;
  finish: (saleId: string) => D1PreparedStatement[];
};

export async function saveSale(
  env: Env,
  deps: PosDependencies,
  context: PosContext,
  command: Command,
  id?: string,
  submit = false,
  bookingDraft?: BookingDraft,
) {
  const { db, identity, profile, config, now } = context;
  const actor = identity.user_id;
  const body = bookingDraft?.body ?? command.body;
  const settlement = body.settlement === undefined ? null : object(body.settlement);
  if (settlement) {
    if (!submit || bookingDraft || body.request_bill === true)
      invalid("Submit the sale with its payment details");
    requirePosPermission(context, "allow_process_payment");
  }
  if (body.tip_minor != null && body.tip_minor !== 0) invalid("Enter the tip at checkout");
  if (body.currency_rounding_minor != null && body.currency_rounding_minor !== 0) invalid("Enter currency rounding at checkout");
  const additionalTableBill = boolean(body.additional_table_bill ?? false, "additional_table_bill");
  const existing = id ? await findSale(context, id) : null;
  const saleType = await chooseSaleType(db,identity.business_id,body.sale_type,config.default_sale_type,existing?.sale_type,false,config.allowed_sale_types);
  const deliveryCompany=await chooseDeliveryCompany(db,identity.business_id,saleType.code,body.delivery_company,config.default_delivery_company,existing?.delivery_company);
  if (existing?.status === "bill_requested" && (saleType.code !== existing.sale_type || deliveryCompany !== existing.delivery_company))
    conflict("Cancel Print Bill before editing this bill.","BILL_REQUESTED");
  // Registers resuming an existing hosted sale must use the revision they read.
  if (body.hosted_revision !== undefined &&
      (!existing || existing.revision !== integer(body.hosted_revision, "hosted_revision", 1)))
    conflict("The bill changed on another register", "BILL_CHANGED");
  checkSplitState(body, existing);
  const moving = body.move_table === true;
  const merging = body.merge_bill === true;
  if ((moving || merging) && (!id || !submit)) invalid("Submit the table change");
  if (moving && existing?.status === "bill_requested")
    return moveRequestedTable(context, command, existing, additionalTableBill);
  if (body.cancel_print_bill === true && existing)
    return saleAction(context, command, existing.id, "cancel-print-bill");
  const { discount, changed: discountChanged } = saleDiscount(context, body.bill_discount, existing);
  if (id && !existing && !submit) missing("Sale");
  if (merging && existing?.status === "bill_requested")
    requirePosPermission(context, "allow_cancel_print_bill");
  const revision = existing
    ? assertRevision(existing, submit ? { revision: existing.revision } : body, merging)
    : 1;
  // The store journal assigns its working day and cashier shift at submission.
  const operating = bookingDraft?.storeEpoch
    ? { day: null, shift: null, businessDate: context.localDate }
    : await operatingContext(context);
  if (submit || body.document_claim != null) useSubmittedBusinessDate(body, operating);
  assertExpectedContext(body, operating);
  const { day, shift, businessDate } = operating;
  const receiptData = existing ? object(JSON.parse(existing.receipt_json)) : {};
  if (body.price_list_rule_id !== undefined)
    receiptData.price_list_rule_id = body.price_list_rule_id == null
      ? null : recordId(body.price_list_rule_id, "price list rule");
  if (submit && body.request_bill === true)
    receiptData.requested_template_name = optionalText(body.requested_template_name, "receipt template");
  const requestedPostingDate = body.posting_date === undefined
    ? (config.cashier_shift_enabled ? null : receiptData.posting_date)
    : body.posting_date;
  const postingDate = billPostingDate(context, requestedPostingDate, businessDate);
  if (existing && (day?.id ?? null) !== existing.working_day_id)
    conflict("The bill belongs to a different working day", "BILL_WORKING_DAY_CHANGED");
  const currency = existing?.currency ?? identity.currency;
  const taxSettings = registerTaxSettings(profile);
  const savedLines: Record<string, unknown>[] = existing ? (await sql(db,
    savedOrderLinesSql,
    existing.id).all<Record<string, unknown>>()).results.map(line => ({
      ...line, modifiers: JSON.parse(String(line.modifiers)),
    })) : [];
  const selectedTaxRuleId = body.tax_rule_id === undefined
    ? receiptData.tax_rule_id
    : recordId(body.tax_rule_id, "tax_rule_id");
  const previousTaxRule: PosTaxRule | null = existing
    ? JSON.parse(existing.tax_rule_json ?? "null") : taxSettings.default_tax_rule;
  const replayedLines = submit && (existing?.status === "submitted" ||
      (existing?.status === "open" && receiptData.booking_id != null)) &&
    body.hosted_revision === existing.revision && body.expected_total_minor === existing.total_minor &&
    !moving && !merging && !discountChanged && (body.voided_lines === undefined ||
      (Array.isArray(body.voided_lines) && body.voided_lines.length === 0)) &&
    (body.tax_rule_id === undefined || selectedTaxRuleId === previousTaxRule?.id) &&
    matchesSubmittedLines(body.lines, savedLines);
  const keepSavedQuote = existing != null && (body.lines === undefined || replayedLines);
  if (body.tax_rule_id !== undefined && selectedTaxRuleId !== previousTaxRule?.id) {
    requirePosPermission(context, "allow_change_tax_rule");
    if (keepSavedQuote) invalid("Include sale lines when changing the tax rule");
  }
  const selectedTaxRule = selectedTaxRuleId == null ? null
    : taxSettings.tax_rules.find((rule) => rule.id === selectedTaxRuleId);
  if (!keepSavedQuote && selectedTaxRuleId != null && !selectedTaxRule)
    invalid("The selected tax rule is no longer available");
  const taxRule: PosTaxRule | null = keepSavedQuote
    ? JSON.parse(existing.tax_rule_json ?? "null")
    : selectedTaxRule ?? taxSettings.default_tax_rule;
  if (selectedTaxRuleId != null) receiptData.tax_rule_id = selectedTaxRuleId;
  const taxMode = keepSavedQuote ? existing.tax_mode : taxRule?.tax_mode ?? taxSettings.tax_mode;
  const taxRate = keepSavedQuote ? existing.tax_rate_bps : taxSettings.tax_rate_bps;
  const note =
    body.note === undefined
      ? (existing?.note ?? null)
      : optionalText(body.note, "note");
  if (body.lines !== undefined && currency !== identity.currency) {
    conflict(
      "The business currency changed. Settle the existing quote or cancel the bill before starting another.",
      "CURRENCY_CHANGED",
    );
  }
  const sale = id ?? newId("possale");
  const table = await chooseTable(context, body.table_id, existing, saleType.requireTable);
  if (merging && existing && table.id !== existing.table_id)
    conflict("The destination bill changed tables", "BILL_CHANGED");
  const merged = merging
    ? await tableMerge(context, body, sale, table.id, day?.id ?? null)
    : null;
  const [customer, lines] = await Promise.all([
    bookingDraft?.customer ?? chooseCustomer(context, body.customer_id, existing),
    !keepSavedQuote
      ? (bookingDraft || existing?.status === "submitted") &&
          Array.isArray(body.lines) && !body.lines.length
        ? []
        : saleLines(env, deps, context, body.lines, currency, taxMode, taxRate, taxRule,
            [...savedLines, ...(merged?.lines ?? [])], bookingDraft?.prices, receiptData.booking_id != null)
      : null,
  ]);
  const keepsCounterCover = existing?.table_id == null && existing?.guest_cover != null &&
    (body.guest_cover === undefined || body.guest_cover === existing.guest_cover);
  const cover = table.id == null
    ? inputGuestCover(body.guest_cover === undefined && existing?.table_id == null
        ? existing?.guest_cover : body.guest_cover, null, config.prompt_guest_cover === true || keepsCounterCover)
    : body.guest_cover === undefined
      ? (existing?.table_id === table.id ? existing.guest_cover : null)
      : inputGuestCover(body.guest_cover, table.id);
  const pricingLines = lines ?? (discountChanged ? savedLines.map(line => {
    const unit = Number(line.unit_price_minor);
    const quantity = Number(line.quantity);
    return {
      ...saleLineTotals(lineGross(unit, quantity), taxMode, taxRate, taxRule, Number(line.discount_minor)),
      allow_discount: Number(line.allow_discount),
      discount_bps: line.discount_bps == null ? null : Number(line.discount_bps),
      unit_price_minor: unit,
      quantity,
    };
  }) : null);
  const amounts = pricingLines ? discountedSaleAmounts(pricingLines, discount, taxMode, taxRate, taxRule) : null;
  const rounding = (existing?.split_rounding_minor ?? 0) + (merged?.source.split_rounding_minor ?? 0);
  if (amounts && pricingLines?.length) amounts.total_minor = Math.max(0, amounts.total_minor + rounding);
  if (amounts && amounts.total_minor > MAX_AMOUNT)
    conflict("The bill exceeds the POS amount limit", "AMOUNT_LIMIT");
  if (body.expected_total_minor !== undefined &&
      integer(body.expected_total_minor, "expected_total_minor", 0) !==
        (amounts?.total_minor ?? existing?.total_minor))
    conflict("The sale total changed. Refresh the bill and review the total.", "PRICE_CHANGED");
  if (merging && (!lines?.length || body.request_bill === true))
    invalid("Submit the merged bill with its items");
  const allowAdditional = table.id != null && (table.id === existing?.table_id
    ? existing.additional_table_bill === 1
    : (!existing || moving) && additionalTableBill);
  const guard = existing
    ? openSaleGuard(openGuard(day, shift), existing, revision)
    : openGuard(day, shift);
  if (!existing || lines?.length) guardWorkingDaySales(context, day, guard);
  if (lines) {
    guard.query += " AND EXISTS (SELECT 1 FROM businesses WHERE id=? AND menu_cache_version=?)";
    guard.params.push(identity.business_id, identity.catalog_version);
    guard.query += " AND EXISTS (SELECT 1 FROM pos_profiles WHERE id=? AND config_json IS ? AND pending_config_json IS ?)";
    guard.params.push(profile.id, profile.config_json, profile.pending_config_json);
  }
  if (table.check) {
    guard.query += ` AND EXISTS (SELECT 1 FROM restaurant_tables t JOIN table_groups g
      ON g.id=t.group_id AND g.business_id=t.business_id AND g.branch_id=t.branch_id
      WHERE t.id=? AND t.business_id=? AND t.branch_id=? AND t.is_active=1 AND g.is_active=1
        AND t.code=? AND t.label=? AND g.id=?)`;
    guard.params.push(
      table.id,
      identity.business_id,
      profile.branch_id,
      table.code,
      table.label,
      table.group_id,
    );
  }
  // A cancelled handoff cannot create a late sale. Retries use the POS command ledger.
  if (command.key.startsWith("booking_sale_")) {
    guard.query += ` AND EXISTS(SELECT 1 FROM bookings bk JOIN pos_sessions sess ON sess.token_hash=?
      WHERE bk.business_id=? AND bk.branch_id=? AND bk.table_id=? AND bk.status='confirmed'
      AND bk.checkin_key=? AND bk.checkin_profile=? AND bk.checkin_operator=?
      AND bk.checkin_device=coalesce(sess.device_credential_id,sess.token_hash))`;
    guard.params.push(identity.token_hash,identity.business_id,profile.branch_id,table.id,
      command.key.slice("booking_sale_".length),profile.id,identity.user_id);
  }
  guardSaleTypes(guard,identity.business_id,saleType.json);
  if (bookingDraft) {
    guard.allowStoreAuthority = bookingDraft.guard.allowStoreAuthority;
    guard.query += " AND (" + bookingDraft.guard.query + ")";
    guard.params.push(...bookingDraft.guard.params);
  }
  const writes: D1PreparedStatement[] = [];
  const rate = existing?.secondary_exchange_rate ?? posExchangeRateString(identity.secondary_exchange_rate);
  if (body.expected_currency !== undefined && body.expected_currency !== currency ||
      body.expected_exchange_rate !== undefined && body.expected_exchange_rate !== rate) {
    conflict("Refresh the bill and review its currency and exchange rate", "PRICE_CHANGED");
  }
  if (bookingDraft?.customer) writes.push(bookingDraft.customer.write);
  if (existing) {
    writes.push(
      sql(
        db,
        `UPDATE sales SET sale_type=?,delivery_company=?,status=?,table_id=?,table_code=?,table_label=?,guest_cover=?,customer_id=?,customer_name=?,note=?,business_date=?,receipt_json=?,
      tax_mode=?,tax_rate_bps=?,tax_rule_json=?,additional_table_bill=?,bill_discount_json=?,split_rounding_minor=?,
      ${amountColumns.map((column) => `${column}=COALESCE(?,${column})`).join(",")},
      revision=revision+1,updated_at=?,updated_by=? WHERE id=?`,
        saleType.code,
        deliveryCompany,
        submit ? (body.request_bill === true ? "bill_requested" : "submitted") : existing.status,
        table.id,
        table.code,
        table.label,
        cover,
        customer.id,
        customer.name,
        note,
        requestedPostingDate == null && body.posting_date === undefined ? existing.business_date : postingDate,
        JSON.stringify({ ...receiptData, posting_date: requestedPostingDate == null ? null : postingDate }),
        taxMode,
        taxRate,
        keepSavedQuote ? existing.tax_rule_json : taxRule ? JSON.stringify(taxRule) : null,
        Number(allowAdditional),
        discount == null ? null : JSON.stringify(discount),
        rounding,
        ...amountColumns.map((column) => amounts?.[column] ?? null),
        now,
        actor,
        sale,
      ),
    );
  } else {
    const receipt = JSON.stringify({
      ...receiptData,
      opening_shift_id: shift?.id ?? null,
      ...(bookingDraft ? { booking_id: body.booking_id, booking_routing: bookingDraft.routing } : {}),
      ...(bookingDraft?.storeEpoch ? { store_booking_epoch: bookingDraft.storeEpoch } : {}),
      ...(selectedTaxRuleId == null ? {} : { tax_rule_id: selectedTaxRuleId }),
      ...(requestedPostingDate == null ? {} : { posting_date: postingDate }),
      created_by_name: identity.display_name,
      business_name: identity.business_name,
      profile_name: profile.name,
      branch_name: profile.branch_name,
    });
    writes.push(
      sql(
        db,
        `INSERT INTO sales (id,sale_type,delivery_company,business_id,branch_id,profile_id,working_day_id,status,business_date,
      currency,secondary_exchange_rate,tax_mode,tax_rate_bps,tax_rule_json,${amountColumns.join(",")},table_id,table_code,
      table_label,guest_cover,customer_id,customer_name,receipt_json,note,created_at,created_by,updated_at,updated_by,additional_table_bill,bill_discount_json)
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,${amountInserts},?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
        sale,
        saleType.code,
        deliveryCompany,
        identity.business_id,
        profile.branch_id,
        profile.id,
        day?.id ?? null,
        submit ? (body.request_bill === true ? "bill_requested" : "submitted") : "open",
        postingDate,
        currency,
        posExchangeRateString(identity.secondary_exchange_rate),
        taxMode,
        taxRate,
        taxRule ? JSON.stringify(taxRule) : null,
        ...amountColumns.map((column) => amounts![column]),
        table.id,
        table.code,
        table.label,
        cover,
        customer.id,
        customer.name,
        receipt,
        note,
        now,
        actor,
        now,
        actor,
        Number(allowAdditional),
        discount == null ? null : JSON.stringify(discount),
      ),
    );
  }
  if (lines) {
    writes.push(...await writeOrderLines(context, guard, sale, lines, body, taxMode, taxRate, taxRule, merged?.lines, false, settlement != null));
    if (!submit && body.hold_order === true && existing?.status === "submitted") {
      const unsubmitted = list(body.lines, "lines", 60).map(object)
        .filter(line => line.status === "new" && line.line_key != null)
        .map(line => recordId(line.line_key, "line key"));
      const submitted = savedLines.filter(line => line.status === "submitted").map(line => line.line_key);
      writes.push(sql(db, `UPDATE sale_products SET status='new'
        WHERE sale_id=? AND status='submitted' AND line_key IN (SELECT value FROM json_each(?))
        AND line_key NOT IN (SELECT value FROM json_each(?))`,
        sale, JSON.stringify(unsubmitted), JSON.stringify(submitted)));
    }
  }
  if (!lines && (replayedLines || settlement))
    writes.push(...await savedSaleCommissions(context, guard, sale, replayedLines ? body.lines : undefined, settlement != null));
  if (submit && !settlement && !moving && !merging)
    writes.push(...startSubmittedServiceTimings(context, sale, { fullOrder: true }));
  if (submit && body.request_bill === true && !existing?.document_number)
    writes.push(issueDocuments(context, "sale", businessDate, [{ id: sale, claim: body.document_claim }], "print_bill"));
  if (merged) writes.push(voidMergedSource(context, guard, merged.source, sale));
  if (bookingDraft) writes.push(...bookingDraft.finish(sale));
  if (settlement) {
    const total = amounts?.total_minor ?? existing!.total_minor;
    const tip = integer(settlement.tip_minor ?? 0, "tip_minor", 0, MAX_AMOUNT - total);
    const adjustment = currencyRounding(settlement);
    const types = await paymentTypes(context);
    const entries = salePayments(settlement.payments, types, {
      currency, secondary_exchange_rate: rate, total_minor: total,
    }, tip, adjustment, config.currency_rounding_enabled === true);
    await requirePaymentCustomer(context, types, entries, customer.id);
    writes.push(
      sql(db, `UPDATE sales SET status='paid',shift_id=?,tip_minor=?,settled_at=?,settled_by=?,
        receipt_json=json_set(receipt_json,'$.closed_by_name',?)
        WHERE id=?`, shift?.id ?? null, tip, now, actor, identity.display_name, sale),
      issueDocuments(context, "sale", businessDate, [{ id: sale }], "close_order"),
      sql(db, "UPDATE sales SET currency_rounding_minor=?,currency_rounding_rule=? WHERE id=?",
        adjustment, adjustment ? "cash_secondary_v1" : null, sale),
      insertSalePayments(db, sale, entries),
      ...updateShiftActivity(context, shift),
      promoteProfile(context),
    );
  }
  return command.commit(existing ? 200 : 201, guard, writes, resultOf(sale));
}

async function writeOrderLines(context: PosContext, guard: Guard, sale: string, lines: Record<string, unknown>[],
  body: Record<string, unknown>, taxMode: string, taxRate: number, taxRule: PosTaxRule | null,
  mergedLines: Record<string, unknown>[] = [], append = false, checkout = false) {
  const { db, identity, now } = context;
  const session = newId("order");
  const inputs = list(body.lines, "lines", 60);
  const { results: prior } = await sql(db, `SELECT l.id,l.line_key,l.line_number,l.product_id,l.portion_id,l.revenue_group,l.status,l.unit_price_minor,
    l.service_duration_min
    FROM sale_products l JOIN sales s ON s.id=l.sale_id
    WHERE s.id=? AND s.business_id=? AND s.profile_id=?`, sale, identity.business_id, context.profile.id)
    .all<{id:string; line_key:string; line_number:number; product_id:string; portion_id:string|null;
      revenue_group:string; status:string; unit_price_minor:number; service_duration_min:number|null}>();
  const priorKeys = new Map(prior.map(row => [row.line_key, row]));
  const mergedKeys = new Map(mergedLines.map(row => [row.line_key, row]));
  const keys = new Set<string>();
  const lastNumber = append ? prior.reduce((max, line) => Math.max(max, line.line_number), 0) : 0;
  const snapshots = lines.map((line, i) => {
    const input = object(inputs[i]);
    const legacyKey = `legacy_${i + 1}`;
    const samePosition = prior.find(row => row.line_number === i + 1 && row.product_id === line.product_id);
    const key = append ? newId("line") : input.line_key == null
      ? samePosition?.line_key ?? (priorKeys.has(legacyKey) ? newId("line") : legacyKey)
      : recordId(input.line_key, "line_key");
    if (priorKeys.get(key)?.status === "void") conflict("This order line was voided", "BILL_CHANGED");
    if (keys.has(key)) invalid("Duplicate order line");
    keys.add(key);
    const merged = mergedKeys.get(key);
    const source = priorKeys.get(key) ?? merged;
    const savedDuration = source?.product_id === line.product_id && source?.portion_id === line.portion_id
      ? serviceDurationMinutes(source?.service_duration_min) : null;
    const date = input.ordered_at == null ? now : string(input.ordered_at, "ordered_at", 40);
    if (!Number.isFinite(Date.parse(date))) invalid("Invalid order date");
    return { ...line, product_id: line.product_id, line_number: append ? lastNumber + i + 1 : line.line_number, revenue_group: priorKeys.get(key)?.revenue_group ?? merged?.revenue_group ?? null, category_id: merged?.category_id, category_name: merged?.category_name,
      line_key: key, service_duration_min: savedDuration ?? serviceDurationMinutes(line.service_duration_min),
      order_session: recordId(input.order_session ?? session, "order_session"),
      ordered_at: date, ordered_by: merged?.ordered_by ?? identity.user_id,
      ordered_by_name: merged?.ordered_by_name ?? identity.display_name };
  });
  const commissionWrites = await planSaleCommissions(context, guard, sale, snapshots.map((line, index) => {
    const prior = priorKeys.get(line.line_key);
    const replacedProduct = prior != null && prior.product_id !== line.product_id;
    const source = prior && !replacedProduct ? prior.id : mergedKeys.get(line.line_key)?.id;
    return { key: line.line_key, productId: String(line.product_id), sourceId: source as string | undefined,
      commissions: object(inputs[index]).commissions, replacedProduct };
  }), checkout);
  const serialized = JSON.stringify(snapshots);
  if (new TextEncoder().encode(serialized).length > 384_000) invalid("The bill contains too much product and modifier data");
  const columns = savedLineColumns.trim().split(/\s+/);
  const insert = [...columns, ...orderColumns.split(" "), "category_id", "category_name"];
  if (append) {
    return [sql(db, `INSERT INTO sale_products(sale_id,${insert.join(",")},modifiers_json)
      SELECT ?,${insert.map(c => `json_extract(value,'$.${c}')`).join(",")},json_extract(value,'$.modifiers')
      FROM json_each(?)`, sale, serialized), ...commissionWrites];
  }
  const voidWrites: D1PreparedStatement[] = [];
  const removedKeys = new Set<string>();
  for (const raw of list(body.voided_lines ?? [], "voided_lines", 5000)) {
    const change = object(raw);
    const key = recordId(change.line_key, "line_key");
    const sourceKey = recordId(change.source_line_key, "source_line_key");
    if (removedKeys.has(key) || keys.has(key)) invalid("Duplicate voided line");
    removedKeys.add(key);
    if (priorKeys.get(key)?.status === "void") continue;
    const source = priorKeys.get(sourceKey);
    if (!source || source.status !== "submitted" || (key !== sourceKey && priorKeys.has(key))) {
      conflict("The submitted item changed", "BILL_CHANGED");
    }
    const quantity = saleQuantity(change.quantity);
    const reason = string(change.void_reason, "void_reason", 250);
    const edits = saleLineEdits(change);
    const amounts = saleLineTotals(lineGross(source.unit_price_minor, quantity), taxMode, taxRate, taxRule,
      edits.discount_minor, edits.discount_bps);
    const values: Record<string, string | number | null> = {
      quantity, ...amounts, void_reason: reason,
      discount_bps: edits.discount_bps,
      discount_note: edits.discount_note,
    };
    if (key === sourceKey) {
      voidWrites.push(sql(db, `UPDATE sale_products SET ${Object.keys(values).map(c => c + "=?").join(",")}
        WHERE sale_id=? AND line_key=?`, ...Object.values(values), sale, key));
    } else {
      const fields = [...insert, "modifiers_json", "void_reason", "status"];
      Object.assign(values, { id: newId("posl"), line_key: key, status: "void" });
      const expressions = fields.map(c => c === "line_number" ? "-(SELECT MAX(rowid)+1 FROM sale_products)"
        : Object.hasOwn(values, c) ? "?" : c);
      voidWrites.push(sql(db, `INSERT INTO sale_products(sale_id,${fields.join(",")})
        SELECT sale_id,${expressions.join(",")} FROM sale_products WHERE sale_id=? AND line_key=?`,
        ...fields.filter(c => Object.hasOwn(values, c)).map(c => values[c]), sale, sourceKey));
    }
  }
  const mergeSnapshots = mergedLines.filter((line) => keys.has(String(line.line_key)));
  const mergedKeysJson = JSON.stringify(mergeSnapshots.map(({ id, line_key }) => ({ id, line_key })));
  return [
    sql(db, `DELETE FROM sale_products WHERE sale_id=? AND status='new'
      AND line_key NOT IN (SELECT value FROM json_each(?))`, sale, JSON.stringify([...keys])),
    sql(db, `UPDATE sale_products SET line_number=-rowid,
      status=CASE WHEN line_key IN (SELECT value FROM json_each(?)) THEN status ELSE 'void' END
      WHERE sale_id=? AND status<>'void'`, JSON.stringify([...keys]), sale),
    ...voidWrites,
    sql(db, `INSERT INTO sale_products(sale_id,${insert.join(",")},modifiers_json)
      SELECT ?,${insert.map(c => `json_extract(value,'$.${c}')`).join(",")},json_extract(value,'$.modifiers')
      FROM json_each(?) WHERE true ON CONFLICT(sale_id,line_key) DO UPDATE SET
      ${columns.filter(c => c !== "id").map(c => `${c}=excluded.${c}`).join(",")}, modifiers_json=excluded.modifiers_json`,
      sale, serialized),
    ...(mergeSnapshots.length ? [sql(db, `INSERT INTO sale_product_commission(business_id,branch_id,sale_product_id,employee_id,rate_type,rate_minor,duration_min,note)
      SELECT c.business_id,c.branch_id,destination.id,c.employee_id,c.rate_type,c.rate_minor,c.duration_min,c.note
      FROM json_each(?) source
      JOIN sale_product_commission c ON c.sale_product_id=source.value->>'id'
      JOIN sale_products destination ON destination.sale_id=? AND destination.line_key=source.value->>'line_key'
      WHERE c.business_id=? AND c.branch_id=?
      ON CONFLICT(sale_product_id,employee_id,rate_type) DO NOTHING`,
      mergedKeysJson, sale, identity.business_id, context.profile.branch_id),
      sql(db, `INSERT INTO sale_service_timing
        (sale_product_id,employee_id,business_id,branch_id,service_started_at,planned_duration_min,service_completed_at)
        SELECT destination.id,t.employee_id,t.business_id,t.branch_id,t.service_started_at,t.planned_duration_min,t.service_completed_at
        FROM json_each(?) source JOIN sale_service_timing t ON t.sale_product_id=source.value->>'id'
        JOIN sale_products destination ON destination.sale_id=? AND destination.line_key=source.value->>'line_key'
        WHERE t.business_id=? AND t.branch_id=? ON CONFLICT(sale_product_id,employee_id) DO NOTHING`,
        mergedKeysJson, sale, identity.business_id, context.profile.branch_id)] : []),
    ...commissionWrites,
  ];
}

function salePayments(
  input: unknown,
  types: PaymentType[],
  sale: Pick<Sale, "currency" | "secondary_exchange_rate" | "total_minor">,
  tip: number,
  rounding: number = 0,
  roundingEnabled: boolean = false,
) {
  const entries = list(input, "payments", 60).map((raw, index) => {
    const entry = object(raw);
    const id = recordId(entry.payment_type_id, "payment_type_id");
    const currency = currencyOf(entry.currency);
    const type = types.find(
      (type) => type.id === id && type.currency === currency,
    );
    if (!type)
      invalid("Use a payment type and currency accepted by this profile");
    const entryType = choice(entry.entry_type ?? "tender", "entry_type", [
      "tender",
      "change",
    ] as const);
    if (entryType === "change" && type.kind !== "cash")
      invalid("Change requires a cash payment type");
    const amount = integer(entry.amount_minor, "amount_minor", 1);
    return {
      id: newId("pospay"),
      line_number: index + 1,
      payment_type_id: type.id,
      payment_type_name: type.name,
      payment_kind: type.kind,
      payment_type_group: type.payment_type_group ?? ({ cash: 'Cash', card: 'Credit Card', qr: 'QR Payment', other: 'Other' } as const)[type.kind],
      currency,
      entry_type: entryType,
      amount_minor: entryType === "change" ? -amount : amount,
      reference: optionalText(entry.reference, "payment reference", 160),
      reverses_payment_id: null,
    };
  });
  const net = { USD: 0, KHR: 0 };
  const cash = { USD: 0, KHR: 0 };
  const billOnly = { USD: 0, KHR: 0 };
  for (const entry of entries) {
    net[entry.currency] += entry.amount_minor;
    if (entry.payment_kind === "cash")
      cash[entry.currency] += entry.amount_minor;
    if (entry.payment_kind === "other")
      billOnly[entry.currency] += entry.amount_minor;
  }
  if (cash.USD < 0 || cash.KHR < 0)
    invalid("Change cannot exceed cash tendered in that currency");
  const secondary = sale.currency === "USD" ? "KHR" : "USD";
  const inBaseCurrency = (amounts: typeof net) =>
    amounts[sale.currency] +
    secondaryToPrimary(
      amounts[secondary],
      sale.currency,
      sale.secondary_exchange_rate,
    );
  if (rounding !== 0 && (!roundingEnabled || !entries.length ||
      entries.some(entry => entry.payment_kind !== "cash" || entry.currency !== secondary || entry.entry_type !== "tender") ||
      net[secondary] !== primaryToSecondary(sale.total_minor + tip, sale.currency, sale.secondary_exchange_rate) ||
      rounding !== inBaseCurrency(net) - sale.total_minor - tip))
    conflict("Invalid currency rounding adjustment", "INVALID_CURRENCY_ROUNDING");
  if (inBaseCurrency(net) !== sale.total_minor + tip + rounding)
    conflict(
      "Net payments must match the bill plus any tip",
      "PAYMENT_TOTAL_MISMATCH",
    );
  if (tip > 0 && inBaseCurrency(billOnly) > sale.total_minor)
    conflict("Tips must be paid with cash, card, or QR", "TIP_PAYMENT_REQUIRED");
  return entries;
}

function currencyRounding(body: Record<string, unknown>): number {
  const amount = integer(body.currency_rounding_minor ?? 0, "currency_rounding_minor", -MAX_AMOUNT, MAX_AMOUNT);
  if (amount !== 0 && body.currency_rounding_rule !== "cash_secondary_v1")
    invalid("Unsupported currency rounding rule");
  return amount;
}

async function paymentCustomerStatus(context: PosContext, id: string) {
  if (id === `walkin_${context.identity.business_id}`) return "walk_in";
  const row = await sql(context.db, "SELECT is_walk_in FROM pos_customers WHERE business_id=? AND id=?",
    context.identity.business_id, id).first<{ is_walk_in: number }>();
  return row ? (row.is_walk_in ? "walk_in" : "named") : "unknown";
}

async function requirePaymentCustomer(
  context: PosContext,
  types: PaymentType[],
  entries: ReturnType<typeof salePayments>,
  customerId: string,
  allowNewCustomer = false,
) {
  const required = entries.find(entry => entry.entry_type === "tender" && entry.amount_minor > 0 &&
    types.some(type => type.id === entry.payment_type_id && type.currency === entry.currency && type.require_customer));
  if (!required) return;
  const status = await paymentCustomerStatus(context, customerId);
  if (status === "walk_in" || (status === "unknown" && !allowNewCustomer))
    invalid(`Select a customer before using ${required.payment_type_name}`);
}

function insertSalePayments(
  db: D1Database,
  id: string,
  entries: ReturnType<typeof salePayments>,
) {
  return sql(
    db,
    `INSERT INTO sale_payments(sale_id,${paymentColumns.replaceAll(/\s+/g, ",")})
    SELECT ?,${paymentColumns
      .split(/\s+/)
      .map((column) => column === 'line_number'
        ? `(SELECT COALESCE(MAX(line_number),0) FROM sale_payments WHERE sale_id=?) + json_extract(value,'$.line_number')`
        : `json_extract(value,'$.${column}')`)
      .join(",")}
    FROM json_each(?)`,
    id, id,
    JSON.stringify(entries),
  );
}

async function checkout(
  context: PosContext,
  command: Command,
  sale: Sale,
  revision: number,
) {
  requirePosPermission(context,"allow_process_payment");
  checkSplitState(command.body, sale);
  const { db, identity, now } = context;
  const saleType=await chooseSaleType(db,identity.business_id,command.body.sale_type,context.config.default_sale_type,sale.sale_type,false,context.config.allowed_sale_types);
  if (!sale.table_id && saleType.requireTable)
    invalid("This sale type requires a table");
  const deliveryCompany=await chooseDeliveryCompany(db,identity.business_id,saleType.code,command.body.delivery_company,context.config.default_delivery_company,sale.delivery_company);
  if (sale.status === "bill_requested" && (saleType.code !== sale.sale_type || deliveryCompany !== sale.delivery_company))
    conflict("Cancel Print Bill before editing this bill.","BILL_REQUESTED");
  const expected = integer(
    command.body.expected_total_minor,
    "expected_total_minor",
    0,
  );
  if (expected !== sale.total_minor)
    conflict("Refresh the bill and confirm its saved total", "BILL_CHANGED");
  const operating = await operatingContext(context);
  if (command.body.document_claim != null) useSubmittedBusinessDate(command.body, operating);
  assertExpectedContext(command.body, operating);
  const { day, shift, businessDate } = operating;
  const savedPostingDate = object(JSON.parse(sale.receipt_json)).posting_date;
  const postingDate = billPostingDate(context, command.body.posting_date === undefined
    ? (context.config.cashier_shift_enabled ? null : savedPostingDate)
    : command.body.posting_date, businessDate);
  if ((day?.id ?? null) !== sale.working_day_id)
    conflict("The bill belongs to a different working day", "BILL_WORKING_DAY_CHANGED");
  const tip = integer(command.body.tip_minor ?? 0, "tip_minor", 0, MAX_AMOUNT - sale.total_minor);
  const types = await paymentTypes(context);
  const adjustment = currencyRounding(command.body);
  const entries = salePayments(
    command.body.payments,
    types,
    sale,
    tip, adjustment, context.config.currency_rounding_enabled === true,
  );
  const customer = await chooseCustomer(context, command.body.customer_id, sale);
  if (customer.id !== sale.customer_id &&
      (await paymentCustomerStatus(context, sale.customer_id) !== "walk_in" ||
       await paymentCustomerStatus(context, customer.id) !== "named")) {
    conflict("Reload the bill before changing its customer.", "BILL_CHANGED");
  }
  await requirePaymentCustomer(context, types, entries, customer.id);
  const guard = openSaleGuard(openGuard(day, shift), sale, revision);
  guardSaleTypes(guard,identity.business_id,saleType.json);
  const commissions = await savedSaleCommissions(context, guard, sale.id, command.body.commission_lines, true);
  return command.commit(
    200,
    guard,
    [
      sql(
        db,
        `UPDATE sales SET sale_type=?,delivery_company=?,customer_id=?,customer_name=?,status='paid',revision=revision+1,shift_id=?,business_date=?,tip_minor=?,
      updated_at=?,updated_by=?,settled_at=?,settled_by=?,receipt_json=json_set(receipt_json,'$.closed_by_name',?) WHERE id=?`,
        saleType.code,
        deliveryCompany,
        customer.id,
        customer.name,
        shift?.id ?? null,
        postingDate,
        tip,
        now,
        identity.user_id,
        now,
        identity.user_id,
        identity.display_name,
        sale.id,
      ),
      issueDocuments(context, "sale", businessDate, [{ id: sale.id, claim: command.body.document_claim }], "close_order"),
      sql(db, "UPDATE sales SET currency_rounding_minor=?,currency_rounding_rule=? WHERE id=?",
        adjustment, adjustment ? "cash_secondary_v1" : null, sale.id),
      ...commissions,
      insertSalePayments(db, sale.id, entries),
      ...updateShiftActivity(context, shift),
      promoteProfile(context),
    ],
    resultOf(sale.id),
  );
}

// A recovery is authorized by an owner but belongs to the original register operator.
async function receiptActorName(context: PosContext) {
  if (!context.storeImport?.recovery) return context.identity.display_name;
  return sql(context.db, "SELECT display_name FROM users WHERE id=?", context.identity.user_id).first<string>("display_name");
}

export async function importStoreSale(
  context: PosContext,
  command: Command,
  types: PaymentType[],
  status: "paid" | "submitted" | "bill_requested" = "paid",
) {
  const { db, identity, profile, now } = context;
  if (status === "paid") requirePosPermission(context,"allow_process_payment");
  const body = command.body;
  const additionalTableBill = boolean(body.additional_table_bill ?? false, "additional_table_bill");
  const id = context.storeImport!.resourceId;
  if (status === "submitted" && body.request_bill === true) status = "bill_requested";
  if (status !== "paid" && body.tip_minor != null && body.tip_minor !== 0) {
    invalid("Enter the tip at checkout");
  }
  const previous = await findSale(context,id);
  const storeEpoch = context.storeImport!.epoch;
  const priorReceipt = previous ? object(JSON.parse(previous.receipt_json)) : null;
  const takingStagedBill = previous?.status === "open" && previous.working_day_id == null &&
    priorReceipt?.store_booking_epoch === storeEpoch;
  const saleType=await chooseSaleType(db,identity.business_id,body.sale_type,context.config.default_sale_type,previous?.sale_type,true,context.config.allowed_sale_types);
  const deliveryCompany=await chooseDeliveryCompany(db,identity.business_id,saleType.code,body.delivery_company,context.config.default_delivery_company,previous?.delivery_company,true);
  if (previous?.status === "bill_requested" && (saleType.code !== previous.sale_type || deliveryCompany !== previous.delivery_company))
    conflict("Cancel Print Bill before editing this bill.","BILL_REQUESTED");
  checkSplitState(body, previous);
  const moving = body.move_table === true;
  const merging = body.merge_bill === true;
  if ((merging && status !== "submitted") || (moving && status === "paid"))
    invalid("Submit the table change");
  if (moving && previous?.status === "bill_requested")
    return moveRequestedTable(context, command, previous, additionalTableBill);
  if (previous?.status === "bill_requested" && merging)
    requirePosPermission(context, "allow_cancel_print_bill");
  const savedLines: Record<string, unknown>[] = previous ? (await sql(db,
    savedOrderLinesSql,
    id).all<Record<string, unknown>>()).results.map(line => ({
      ...line, modifiers: JSON.parse(String(line.modifiers)),
    })) : [];
  if (previous?.status === "bill_requested" && status !== "paid" && !merging)
    conflict("Cancel Print Bill before editing this bill.", "BILL_REQUESTED");
  const currency = currencyOf(body.currency);
  const rate = string(body.exchange_rate, "exchange_rate", 80);
  const taxMode = choice(body.tax_mode, "tax_mode", [
    "disabled",
    "inclusive",
    "exclusive",
  ] as const);
  const taxRate = integer(body.tax_rate_bps, "tax_rate_bps", 0, 10_000);
  const taxRule = body.tax_rule == null ? null : readTaxRules([body.tax_rule])[0];
  if (taxRule && taxMode !== taxRule.tax_mode)
    invalid("The saved tax rule must match tax_mode");
  const operating = await operatingContext(context);
  if (body.expected_context === undefined)
    invalid("The saved sale needs its operating context");
  assertExpectedContext(body, operating);
  const { day, shift, businessDate } = operating;
  if (previous && !takingStagedBill && (day?.id ?? null) !== previous.working_day_id)
    conflict("The bill belongs to a different working day", "BILL_WORKING_DAY_CHANGED");
  const postingDate = billPostingDate(context, body.posting_date, businessDate);
  const table = body.table_id == null ? null : recordId(body.table_id, "table_id");
  if (merging && previous && table !== previous.table_id)
    conflict("The destination bill changed tables", "BILL_CHANGED");
  const merged = merging
    ? await tableMerge(context, body, id, table, day?.id ?? null)
    : null;
  const pricingHistory: Record<string, unknown>[] = [...savedLines, ...(merged?.lines ?? [])];
  const inputs = list(body.lines, "lines", 60).map(object);
  // Look up new products once. A register snapshot can further restrict the catalog permission.
  const productIds = [...new Set(inputs.map(line => recordId(line.product_id, "product_id")))];
  const catalogFlags = new Map(productIds.length ? (await sql(db,
    "SELECT id,allow_discount FROM products WHERE business_id=? AND id IN (SELECT value FROM json_each(?))",
    identity.business_id, JSON.stringify(productIds),
  ).all<{ id: string; allow_discount: number }>()).results.map(row => [row.id, row.allow_discount] as const) : []);
  const lines = inputs.map((line, index) => {
    const quantity = saleQuantity(line.quantity);
    const unit = integer(line.unit_price_minor, "unit_price_minor", 0);
    const gross = lineGross(unit, quantity);
    const edits = saleLineEdits(line);
    const previousLine = pricingHistory.find(old => line.line_key != null && old.line_key === line.line_key);
    requireLinePermissions(context, { ...line, ...edits }, previousLine);
    const amounts = saleLineTotals(gross, taxMode, taxRate, taxRule, edits.discount_minor, edits.discount_bps);
    if (
      amounts.subtotal_minor !== line.subtotal_minor ||
      amounts.discount_minor !== edits.discount_minor ||
      amounts.tax_minor !== line.tax_minor ||
      amounts.total_minor !== line.total_minor ||
      (["tax_1_amount", "tax_2_amount", "tax_3_amount"] as const).some(
        (column) => line[column] !== undefined && amounts[column] !== line[column],
      ) ||
      (line.total_tax_amount !== undefined && amounts.tax_minor !== line.total_tax_amount) ||
      (line.total_amount !== undefined && amounts.total_minor !== line.total_amount)
    ) {
      invalid("The saved line amounts do not match the saved price and tax");
    }
    const modifiers = list(line.modifiers ?? [], "modifiers", 120).map(
      (rawModifier) => {
        const modifier = object(rawModifier);
        return {
          id: recordId(modifier.id, "modifier_id"),
          group_id: recordId(modifier.group_id, "group_id"),
          label_km:
            optionalText(modifier.label_km, "modifier label", 250) ?? "",
          label_en:
            optionalText(modifier.label_en, "modifier label", 250) ?? "",
          label_zh:
            optionalText(modifier.label_zh, "modifier label", 250) ?? "",
          price_minor: integer(
            modifier.price_minor,
            "modifier price",
            -MAX_AMOUNT,
          ),
        };
      },
    );
    if (
      new Set(modifiers.map((modifier) => modifier.id)).size !==
      modifiers.length
    ) {
      invalid("Use distinct modifiers for each line");
    }
    const editedUnit = edits.is_free
      ? 0
      : edits.base_price_override_minor == null
        ? unit
        : edits.base_price_override_minor + modifiers.reduce((sum, option) => sum + option.price_minor, 0);
    if (editedUnit !== unit) invalid("The saved unit price does not match the line edits");
    return {
      id: newId("posl"),
      line_number: index + 1,
      product_id: recordId(line.product_id, "product_id"),
      product_code: optionalText(line.product_code, "product code", 250),
      product_name: string(line.product_name, "product name", 250),
      allow_discount: previousLine && previousLine.product_id === line.product_id
        ? Number(previousLine.allow_discount)
        : Number(catalogFlags.get(String(line.product_id)) === 1 && line.allow_discount !== false),
      portion_id:
        line.portion_id == null
          ? null
          : recordId(line.portion_id, "portion_id"),
      portion_name: optionalText(line.portion_name, "portion name", 250),
      service_duration_min: line.service_duration_min == null
        ? null : integer(line.service_duration_min, "service duration", 1, Number.MAX_SAFE_INTEGER),
      unit: optionalText(line.unit, "unit", 250) ?? previousLine?.unit ?? null,
      price_list_id:
        line.price_list_id === ""
          ? ""
          : recordId(line.price_list_id, "price_list_id"),
      quantity,
      unit_price_minor: unit,
      ...edits,
      ...amounts,
      modifiers,
    };
  });
  if (!lines.length && (merging || !["submitted","bill_requested"].includes(previous?.status ?? "")))
    invalid("A bill needs at least one line");
  const { discount, changed: discountChanged } = saleDiscount(context, body.bill_discount, previous);
  const amounts = discountedSaleAmounts(lines, discount, taxMode, taxRate, taxRule);
  const rounding = (previous?.split_rounding_minor ?? 0) + (merged?.source.split_rounding_minor ?? 0);
  if (lines.length) amounts.total_minor = Math.max(0, amounts.total_minor + rounding);
  if (amounts.total_minor > MAX_AMOUNT || amounts.total_minor !== body.total_minor) {
    invalid("The saved total must match the lines");
  }
  const tip = integer(body.tip_minor ?? 0, "tip_minor", 0, status === "paid" ? MAX_AMOUNT - amounts.total_minor : 0);
  const adjustment = currencyRounding(body);
  if (status !== "paid" && adjustment !== 0) invalid("Currency rounding applies at checkout only");
  const entries = status !== "paid" ? [] : salePayments(body.payments, types, {
    currency,
    secondary_exchange_rate: rate,
    total_minor: amounts.total_minor,
  }, tip, adjustment, context.config.currency_rounding_enabled === true);
  if (adjustment !== 0) {
    // Historical tender names may be imported, but rounding eligibility must
    // come from server-owned cash methods, never a client-supplied kind.
    const cashCount = await sql(db, `SELECT count(*) AS count FROM json_each(?) saved
      JOIN pos_payment_types t ON t.id=json_extract(saved.value,'$.payment_type_id')
      WHERE t.business_id=? AND t.kind='cash'
        AND (t.currency IS NULL OR t.currency=json_extract(saved.value,'$.currency'))`,
      JSON.stringify(entries), identity.business_id).first<number>("count");
    if (cashCount !== entries.length)
      conflict("Currency rounding requires known cash payment types", "INVALID_CURRENCY_ROUNDING");
  }

  const tableMode = choice(body.table_mode, "table_mode", [
    "disabled",
    "optional",
    "required",
  ] as const);
  // A held online booking can appear before an earlier store order syncs.
  // The signed store order keeps its table without editing the booking bill.
  const stagedCollision = table != null && (!previous || moving) && !additionalTableBill
    ? await sql(db, `SELECT COUNT(*) AS bookings FROM sales
        WHERE business_id=? AND profile_id=? AND table_id=? AND id<>?
          AND status IN ('open','submitted','bill_requested')
        HAVING COUNT(*)=SUM(CASE WHEN status='open'
          AND json_extract(receipt_json,'$.store_booking_epoch')=? THEN 1 ELSE 0 END)`,
        identity.business_id, profile.id, table, id, storeEpoch).first<number>("bookings")
    : null;
  const allowAdditional = table != null && (table === previous?.table_id
    ? previous.additional_table_bill === 1 || (takingStagedBill && additionalTableBill)
    : (!previous || moving) && (additionalTableBill || Boolean(stagedCollision)));
  // Signed store sales use the table rule that applied when they were saved.
  const requireTable = body.sale_type_requires_table === undefined
    ? tableMode === "required" && saleType.code === "dine_in"
    : boolean(body.sale_type_requires_table, "sale_type_requires_table");
  if ((requireTable && !table) || (tableMode === "disabled" && table)) {
    invalid("The table does not match the saved profile mode");
  }
  const keepsCounterCover = previous?.table_id == null && previous?.guest_cover != null && previous.guest_cover === body.guest_cover;
  const cover = inputGuestCover(body.guest_cover, table, context.config.prompt_guest_cover === true || keepsCounterCover);
  const customer = recordId(body.customer_id, "customer_id");
  if (status === "paid") await requirePaymentCustomer(context, types, entries, customer, true);
  const note = optionalText(body.note, "sale note", 500);
  const receipt = object(body.receipt);
  const template = receipt.template === undefined ? undefined : object(receipt.template);
  const cancelPrintReason = priorReceipt?.cancel_print_reason;
  const actorName = await receiptActorName(context);
  const offlineDocumentNumber = savedOfflineDocumentNumber(priorReceipt?.offline_document_number)
    ?? savedOfflineDocumentNumber(body.document_number);
  const savedReceipt = {
    ...(offlineDocumentNumber !== null ? { offline_document_number: offlineDocumentNumber } : {}),
    ...(!priorReceipt || takingStagedBill || Object.hasOwn(priorReceipt, "opening_shift_id")
      ? { opening_shift_id: !priorReceipt || takingStagedBill ? shift?.id ?? null : priorReceipt.opening_shift_id }
      : {}),
    created_by_name: priorReceipt ? priorReceipt.created_by_name : actorName,
    ...(priorReceipt?.booking_id ? { booking_id: priorReceipt.booking_id } : {}),
    ...(priorReceipt?.booking_routing ? { booking_routing: priorReceipt.booking_routing } : {}),
    ...(status === "paid" ? { closed_by_name: actorName } : {}),
    ...(typeof cancelPrintReason === "string" ? { cancel_print_reason: cancelPrintReason } : {}),
    business_name: string(receipt.business_name, "business name", 250),
    profile_name:
      optionalText(receipt.profile_name, "profile name", 250) ?? profile.name,
    branch_name:
      optionalText(receipt.branch_name, "branch name", 250) ??
      profile.branch_name,
    ...(template && { template: {
      title: optionalText(template.title, "receipt title", 500) ?? "",
      footer: optionalText(template.footer, "receipt footer", 500) ?? "",
      show_tax: boolean(template.show_tax, "show_tax"),
    } }),
    ...(receipt.copies === undefined ? {} : { copies: integer(receipt.copies, "copies", 1, 10) }),
  };
  if (previous?.status === "bill_requested" && !merging) {
    const equal = (a: unknown, b: unknown): boolean => {
      if (a === b) return true;
      if (Array.isArray(a) && Array.isArray(b)) return a.length === b.length && a.every((value,i) => equal(value,b[i]));
      if (a && b && typeof a === "object" && typeof b === "object") {
        const left = a as Record<string, unknown>, right = b as Record<string, unknown>;
        const keys = Object.keys(left).sort();
        return keys.join() === Object.keys(right).sort().join() && keys.every(key => equal(left[key],right[key]));
      }
      return false;
    };
    const columns = ["product_id","product_name","portion_id","price_list_id","quantity","unit_price_minor",
      "subtotal_minor","discount_minor","discount_bps","tax_minor","total_minor","note",
      "base_price_override_minor","price_change_reason","free_reason","discount_note"];
    const unchanged = lines.length === savedLines.length && lines.every((line,i) => {
      const old = savedLines[i], next = line as Record<string, unknown>;
      return columns.every(key => (next[key] ?? null) === (old[key] ?? null)) &&
        Boolean(next.is_free) === Boolean(old.is_free) && equal(next.modifiers,old.modifiers) &&
        object((body.lines as unknown[])[i]).line_key === old.line_key;
    });
    const voids = list(body.voided_lines ?? [], "voided_lines", 120).map(object);
    const oldVoids = (await sql(db, "SELECT * FROM sale_products WHERE sale_id=? AND status='void'", id)
      .all<Record<string, unknown>>()).results;
    const unchangedVoids = voids.every(line => {
      const old = oldVoids.find(row => row.line_key === line.line_key);
      return old != null && ["quantity","discount_minor","discount_bps","discount_note","void_reason"]
        .every(key => {
          const defaultValue = key === "discount_minor" ? 0 : null;
          return (line[key] ?? defaultValue) === (old[key] ?? defaultValue);
        });
    });
    const customerAllowed = customer === previous.customer_id || (status === "paid" &&
      await paymentCustomerStatus(context, previous.customer_id) === "walk_in" &&
      await paymentCustomerStatus(context, customer) !== "walk_in");
    if (!unchanged || !unchangedVoids || discountChanged || currency !== previous.currency || rate !== previous.secondary_exchange_rate ||
        taxMode !== previous.tax_mode || taxRate !== previous.tax_rate_bps ||
        !equal(taxRule, JSON.parse(previous.tax_rule_json ?? "null")) ||
        table !== previous.table_id || cover !== previous.guest_cover || !customerAllowed ||
        note !== previous.note || postingDate !== previous.business_date || saleType.code !== previous.sale_type || deliveryCompany !== previous.delivery_company)
      conflict("Cancel Print Bill before editing this bill.", "BILL_REQUESTED");
  }
  const guard = openGuard(day, shift);
  if (!previous || inputs.some(input => {
    const old = savedLines.find(line => line.line_key === input.line_key);
    return !old || old.product_id !== input.product_id || old.portion_id !== (input.portion_id ?? null)
      || Number(input.quantity) > Number(old.quantity) || Number(input.unit_price_minor) > Number(old.unit_price_minor);
  })) guardWorkingDaySales(context, day, guard);
  guardSaleTypes(guard,identity.business_id,saleType.json);
  guard.query += previous
    ? " AND EXISTS (SELECT 1 FROM sales WHERE id=? AND revision=? AND status=?)"
    : " AND NOT EXISTS (SELECT 1 FROM sales WHERE id=?)";
  guard.params.push(...(previous ? [id,previous.revision,previous.status] : [id]));
  guard.query += ` AND NOT EXISTS (
    SELECT 1 FROM restaurant_tables WHERE id=? AND (business_id<>? OR branch_id<>?)
  ) AND NOT EXISTS (
    SELECT 1 FROM pos_customers WHERE id=? AND business_id<>?
  ) AND NOT EXISTS (
    SELECT 1 FROM products WHERE id IN (SELECT value FROM json_each(?)) AND business_id<>?
  ) AND NOT EXISTS (
    SELECT 1 FROM sales WHERE id=?
      AND (business_id<>? OR profile_id<>?
        OR ((working_day_id IS NOT ? OR status NOT IN ('submitted','bill_requested'))
          AND NOT (status='open' AND working_day_id IS NULL
            AND json_extract(receipt_json,'$.store_booking_epoch') IS ?)))
  )`;
  guard.params.push(
    table,
    identity.business_id,
    profile.branch_id,
    customer,
    identity.business_id,
    JSON.stringify(lines.map((line) => line.product_id)),
    identity.business_id,
    id,
    identity.business_id,
    profile.id,
    day?.id ?? null,
    context.storeImport!.epoch,
  );
  const sourceVoid = merged ? voidMergedSource(context, guard, merged.source, id) : null;
  return command.commit(
    201,
    guard,
    [
      sql(
        db,
        `INSERT INTO sales (id,sale_type,delivery_company,business_id,branch_id,profile_id,working_day_id,shift_id,status,business_date,
        currency,secondary_exchange_rate,tax_mode,tax_rate_bps,tax_rule_json,${amountColumns.join(",")},
        table_id,table_code,table_label,guest_cover,customer_id,customer_name,receipt_json,note,
        created_at,created_by,updated_at,updated_by,settled_at,settled_by,additional_table_bill,bill_discount_json,tip_minor,split_rounding_minor)
        VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,${amountInserts},?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET sale_type=excluded.sale_type,delivery_company=excluded.delivery_company,status=excluded.status,revision=sales.revision+1,
          working_day_id=excluded.working_day_id,shift_id=excluded.shift_id,business_date=excluded.business_date,
          tax_mode=excluded.tax_mode,tax_rate_bps=excluded.tax_rate_bps,tax_rule_json=excluded.tax_rule_json,
          ${amountColumns.map((column) => `${column}=excluded.${column}`).join(",")},
          table_id=excluded.table_id,table_code=excluded.table_code,table_label=excluded.table_label,
          guest_cover=excluded.guest_cover,customer_id=excluded.customer_id,customer_name=excluded.customer_name,
          ${body.note === undefined ? "" : "note=excluded.note,"}
          additional_table_bill=excluded.additional_table_bill,
          bill_discount_json=excluded.bill_discount_json,
          tip_minor=excluded.tip_minor,
          split_rounding_minor=excluded.split_rounding_minor,
          receipt_json=excluded.receipt_json,updated_at=excluded.updated_at,updated_by=excluded.updated_by,
          settled_at=excluded.settled_at,settled_by=excluded.settled_by`,
        id,
        saleType.code,
        deliveryCompany,
        identity.business_id,
        profile.branch_id,
        profile.id,
        day?.id ?? null,
        status === "paid" ? shift?.id ?? null : null,
        status,
        postingDate,
        currency,
        rate,
        taxMode,
        taxRate,
        taxRule ? JSON.stringify(taxRule) : null,
        ...amountColumns.map((column) => amounts[column]),
        table,
        optionalText(body.table_code, "table code", 250),
        optionalText(body.table_label, "table label", 250),
        cover,
        customer,
        string(body.customer_name, "customer name", 250),
        JSON.stringify(savedReceipt),
        note,
        now,
        identity.user_id,
        now,
        identity.user_id,
        status === "paid" ? now : null,
        status === "paid" ? identity.user_id : null,
        Number(allowAdditional),
        discount == null ? null : JSON.stringify(discount),
        tip,
        rounding,
      ),
      sql(db, "UPDATE sales SET currency_rounding_minor=?,currency_rounding_rule=? WHERE id=?",
        adjustment, adjustment ? "cash_secondary_v1" : null, id),
      ...await writeOrderLines(context, guard, id, lines, body, taxMode, taxRate, taxRule, merged?.lines, false, status === "paid"),
      ...(status !== "paid" && !moving && !merging
        ? startSubmittedServiceTimings(context, id, { fullOrder: true }) : []),
      ...issueRegisterDocument(context, "sale", businessDate, id, body,
        status === "paid" ? "close_order" : status === "bill_requested" ? "print_bill" : "submit"),
      ...(sourceVoid ? [sourceVoid] : []),
      ...(status === "paid" ? [
        insertSalePayments(db, id, entries),
        ...updateShiftActivity(context, shift),
        promoteProfile(context),
      ] : []),
    ],
    resultOf(id),
  );
}

function inputGuestCover(value: unknown, tableId: string | null, acceptsCounter = false) {
  if (value == null) return null;
  if (tableId == null && !acceptsCounter) invalid("A guest count requires a table or guest-cover profile");
  return integer(value, "guest_cover", 1, 1000);
}

async function paidCorrection(context: PosContext, original: Sale) {
  if (original.status !== "paid" || original.reverses_sale_id)
    conflict("Choose an original paid bill", "SALE_NOT_REVERSIBLE");
  const operating = await operatingContext(context);
  const guard = openGuard(operating.day, operating.shift);
  guard.query += " AND EXISTS (SELECT 1 FROM sales WHERE id=? AND status='paid' AND revision=?) AND NOT EXISTS (SELECT 1 FROM sales WHERE reverses_sale_id=?)";
  guard.params.push(original.id, original.revision, original.id);
  return {operating, guard};
}

async function reopenPaidSale(context: PosContext, command: Command, original: Sale) {
  requirePosPermission(context, "allow_edit_closed_bill");
  const reason = string(command.body.reason, "reason", 500);
  const {operating, guard} = await paidCorrection(context, original);
  // Editing the original bill stays in its payment period. Refunds are separate
  // inverse sales and may post to a later open day or shift.
  if ((operating.shift && original.shift_id !== operating.shift.id) ||
      (operating.day && original.working_day_id !== operating.day.id))
    conflict("Use the working day and shift in which the bill was paid", "BILL_CORRECTION_PERIOD_CLOSED");
  assertExpectedContext(command.body, operating);
  let paidRevision = command.body.revision;
  if (context.storeImport && command.body.checkout_command !== undefined) {
    const source = string(command.body.checkout_command, "checkout command", 128);
    paidRevision = await sql(context.db, `SELECT json_extract(response_json,'$.revision') AS revision FROM pos_commands
      WHERE business_id=? AND profile_id=? AND idempotency_key=? AND json_extract(response_json,'$.id')=?
        AND json_extract(response_json,'$.status')='paid'`, context.identity.business_id,
      context.profile.id, source, original.id).first<number>("revision");
    if (paidRevision == null) conflict("The original checkout has changed", "BILL_CHANGED");
  }
  if (integer(paidRevision, "revision", 1) !== original.revision)
    conflict("The paid bill has changed", "BILL_CHANGED");
  const {db, identity, now} = context;
  return command.commit(200, guard, [
    sql(db, `INSERT INTO pos_sale_reopens(sale_id,paid_revision,reopened_at,reopened_by,reason,paid_snapshot_json)
      SELECT s.id,s.revision,?,?,?,${saleJson} FROM sales s WHERE s.id=?`,
      now,identity.user_id,reason,original.id),
    sql(db, "UPDATE sale_payments SET cancelled_at_revision=? WHERE sale_id=? AND cancelled_at_revision IS NULL",
      original.revision, original.id),
    sql(db, `UPDATE sales SET status='submitted',revision=revision+1,tip_minor=0,currency_rounding_minor=0,currency_rounding_rule=NULL,settled_at=NULL,settled_by=NULL,
      working_day_id=?,shift_id=?,updated_at=?,updated_by=?,
      additional_table_bill=CASE WHEN table_id IS NULL THEN 0 ELSE 1 END,
      receipt_json=json_set(json_remove(receipt_json,'$.closed_by_name'),'$.opening_shift_id',?,
        '$.last_reopen_reason',?,'$.reopened_paid_revision',revision) WHERE id=?`,
      operating.day?.id ?? null,operating.shift?.id ?? null,now,identity.user_id,operating.shift?.id ?? null,reason,original.id),
    ...updateShiftActivity(context, operating.shift),
  ],resultOf(original.id));
}

async function reverse(context: PosContext, command: Command, original: Sale) {
  const { db, identity, now } = context;
  requirePosPermission(context, "allow_void_closed_bill");
  const reason = string(command.body.reason, "reason", 500);
  const {operating, guard} = await paidCorrection(context, original);
  if (command.body.revision !== undefined && integer(command.body.revision, "revision", 1) !== original.revision)
    conflict("The paid bill has changed", "BILL_CHANGED");
  if (
    context.storeImport &&
    (command.body.expected_context === undefined ||
      command.body.expected_total_minor === undefined)
  ) {
    invalid("The reversal needs its operating context and original total");
  }
  if (command.body.document_claim != null) useSubmittedBusinessDate(command.body, operating);
  assertExpectedContext(command.body, operating);
  if (
    command.body.expected_total_minor !== undefined &&
    integer(command.body.expected_total_minor, "expected_total_minor", 0) !==
      original.total_minor
  ) {
    conflict("The original paid total does not match", "BILL_CHANGED");
  }
  if (command.body.expected_currency_rounding_minor !== undefined &&
      integer(command.body.expected_currency_rounding_minor, "expected_currency_rounding_minor", -MAX_AMOUNT, MAX_AMOUNT) !== original.currency_rounding_minor)
    conflict("The original currency rounding does not match", "BILL_CHANGED");
  if (command.body.expected_tip_minor !== undefined &&
      integer(command.body.expected_tip_minor, "expected_tip_minor", 0) !== original.tip_minor) {
    conflict("The original tip does not match", "BILL_CHANGED");
  }
  if (
    await sql(
      db,
      "SELECT 1 FROM sales WHERE reverses_sale_id=?",
      original.id,
    ).first()
  ) {
    conflict("This sale already has a reversal", "SALE_ALREADY_REVERSED");
  }
  const { day, shift, businessDate } = operating;
  const sale = context.storeImport?.resourceId ?? newId("possale");
  const actorName = await receiptActorName(context);
  return command.commit(
    201,
    guard,
    [
      sql(
        db,
        `INSERT INTO sales(id,sale_type,delivery_company,business_id,branch_id,profile_id,working_day_id,shift_id,reverses_sale_id,status,
      business_date,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,tax_rule_json,${amountColumns.join(",")},
      table_id,table_code,table_label,guest_cover,customer_id,customer_name,receipt_json,note,reason,created_at,created_by,
      updated_at,updated_by,settled_at,settled_by,bill_discount_json,tip_minor)
      SELECT ?,sale_type,delivery_company,business_id,branch_id,profile_id,?,?,id,'paid',?,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,
        tax_rule_json,${amountReversal},table_id,table_code,table_label,guest_cover,customer_id,customer_name,
        json_set(receipt_json,'$.created_by_name',?,'$.closed_by_name',?),note,?,?,?,?,?,?,?,bill_discount_json,-tip_minor FROM sales WHERE id=?`,
        sale,
        day?.id ?? null,
        shift?.id ?? null,
        businessDate,
        actorName,
        actorName,
        reason,
        now,
        identity.user_id,
        now,
        identity.user_id,
        now,
        identity.user_id,
        original.id,
      ),
      sql(
        db,
        `INSERT INTO sale_products(id,sale_id,line_number,product_id,revenue_group,product_code,product_name,portion_id,portion_name,service_duration_min,category_id,category_name,
      price_list_id,modifiers_json,quantity,unit_price_minor,${amountColumns.join(",")},note,base_price_override_minor,is_free,price_change_reason,free_reason,discount_bps,discount_note,allow_discount)
      SELECT 'posl_'||lower(hex(randomblob(16))),?,line_number,product_id,revenue_group,product_code,product_name,portion_id,portion_name,service_duration_min,category_id,category_name,
        price_list_id,modifiers_json,-quantity,unit_price_minor,${amountReversal},note,base_price_override_minor,is_free,price_change_reason,free_reason,discount_bps,discount_note,allow_discount
      FROM sale_products WHERE sale_id=? AND status<>'void'`,
        sale,
        original.id,
      ),
      sql(
        db,
        `INSERT INTO sale_payments(id,sale_id,line_number,payment_type_id,payment_type_name,payment_kind,currency,
      entry_type,amount_minor,reference,reverses_payment_id)
      SELECT 'pospay_'||lower(hex(randomblob(16))),?,line_number,payment_type_id,payment_type_name,payment_kind,currency,
        'reversal',-amount_minor,reference,id FROM active_sale_payments WHERE sale_id=?`,
        sale,
        original.id,
      ),
      sql(db, "UPDATE sales SET currency_rounding_minor=?,currency_rounding_rule=? WHERE id=?",
        -original.currency_rounding_minor, original.currency_rounding_rule, sale),
      ...issueRegisterDocument(context, "sale", businessDate, sale, command.body, "close_order"),
      ...updateShiftActivity(context, shift),
    ],
    resultOf(sale),
  );
}

export async function requestTableBills(context: PosContext, command: Command, tableId: string) {
  const bills = list(command.body.bills, "bills", 50).map(raw => {
    const row = object(raw);
    return { id: recordId(row.id, "bill id"), revision: integer(row.revision, "revision", 1) };
  });
  const ids = bills.map(bill => bill.id);
  if (ids.length === 0 || new Set(ids).size !== ids.length) invalid("Choose distinct table bills");
  const operating = await operatingContext(context);
  assertExpectedContext(command.body, operating);
  const guard = openGuard(operating.day, operating.shift);
  guard.query += ` AND NOT EXISTS (
    SELECT 1 FROM json_each(?) bill WHERE NOT EXISTS (
      SELECT 1 FROM sales s WHERE s.id=json_extract(bill.value,'$.id')
      AND s.revision=json_extract(bill.value,'$.revision') AND s.status='submitted'
      AND s.business_id=? AND s.profile_id=? AND s.origin='pos'
      AND s.table_id=? AND s.working_day_id IS ?
      AND NOT EXISTS (SELECT 1 FROM sale_products l WHERE l.sale_id=s.id AND l.status='new')
    )
  )`;
  guard.params.push(JSON.stringify(bills), context.identity.business_id, context.profile.id, tableId, operating.day?.id ?? null);
  const template = optionalText(command.body.requested_template_name, "receipt template");
  const idList = JSON.stringify(ids);
  return command.commit(200, guard, [
    sql(context.db, `UPDATE sales SET status='bill_requested',revision=revision+1,updated_at=?,updated_by=?,
      receipt_json=json_set(receipt_json,'$.requested_template_name',?)
      WHERE id IN (SELECT value FROM json_each(?))`,
      context.now, context.identity.user_id, template, idList),
    issueDocuments(context, "sale", operating.businessDate, bills.map(({ id }) => ({ id })), "print_bill"),
  ], {
    query: `SELECT json_object('bills',json_group_array(json(${saleJson}) ORDER BY picked.key)) AS value
      FROM json_each(?) picked JOIN sales s ON s.id=picked.value`,
    params: [idList],
  });
}

export async function saleAction(
  context: PosContext,
  command: Command,
  id: string,
  action: string,
) {
  if (action === "cancel") requirePosPermission(context, "allow_void_bill");
  const sale = await findSale(context, id);
  if (!sale) missing("Sale");
  if (action === "reopen") return reopenPaidSale(context, command, sale);
  if (action === "reverse") return reverse(context, command, sale);
  if (action === "request-bill" || action === "cancel-print-bill") {
    if (action === "cancel-print-bill") requirePosPermission(context,"allow_cancel_print_bill");
    const revision = context.storeImport ? sale.revision : integer(command.body.revision,"revision",1);
    const allowed = action === "request-bill" ? ["open","submitted"] : ["bill_requested"];
    if (!allowed.includes(sale.status) || revision !== sale.revision)
      conflict("The bill status changed. Refresh the bill.", "BILL_CHANGED");
    const next = action === "request-bill" ? "bill_requested" : "submitted";
    const reason = action === "cancel-print-bill"
      ? optionalText(command.body.reason, "print cancellation reason")
      : null;
    const receipt = object(JSON.parse(sale.receipt_json));
    if (action === "request-bill")
      receipt.requested_template_name = optionalText(command.body.requested_template_name, "receipt template");
    if (reason != null) receipt.cancel_print_reason = reason;
    return command.commit(200, {
      query: "EXISTS (SELECT 1 FROM sales WHERE id=? AND status=? AND revision=?)",
      params: [id,sale.status,revision],
    }, [sql(context.db,
      `UPDATE sales SET status=?,revision=revision+1,updated_at=?,updated_by=?,
         receipt_json=?
       WHERE id=?`,
      next,context.now,context.identity.user_id,JSON.stringify(receipt),id),
      ...(action==="request-bill"?[issueDocuments(context,"sale",sale.business_date,[{id,claim:command.body.document_claim}],"print_bill")]:[])], resultOf(id));
  }

  const revision = assertRevision(sale, context.storeImport && action === "cancel"
    ? { revision: sale.revision }
    : command.body, action === "checkout" || action === "cancel");
  if (action === "checkout") return checkout(context, command, sale, revision);
  const reason = string(command.body.reason, "reason", 500);
  if (context.storeImport && sale.status === "open" &&
      object(JSON.parse(sale.receipt_json)).store_booking_epoch !== context.storeImport.epoch)
    conflict("This bill is owned by another register", "BILL_CHANGED");
  const guard = openSaleGuard(
    { query: "1", params: [], allowReadOnly: true },
    sale,
    revision,
  );
  return command.commit(
    200,
    guard,
    [
      sql(
        context.db,
        `UPDATE sales SET status='cancelled',revision=revision+1,reason=?,updated_at=?,updated_by=? WHERE id=?`,
        reason,
        context.now,
        context.identity.user_id,
        id,
      ),
      promoteProfile(context),
    ],
    resultOf(id),
  );
}
