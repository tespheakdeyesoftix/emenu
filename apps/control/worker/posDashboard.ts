import type { DashboardBreakdown, DashboardCurrency, DashboardDetail, DashboardReport, DashboardReviewKind, DashboardReviewRow, DashboardSale, DashboardSummary } from "../../../shared/posDashboard";
import { choice, conflict, invalid, missing, pagination, recordId, respond, sql } from "./posApiCore";
import { saleTypeNameSql } from "./posSaleTypes";
import { deliveryCompanyNameSql } from "./posDeliveryCompanies";
import { cachedReportData, reportToken } from "./saleReportCache";
import { cachedOperationDirectory } from "./posAdminOperations";
import { allocateDashboardNet, convertDashboardLines, convertDashboardMoney, dashboardTaxes, emptyDashboardSummary, roundRatio, type DashboardLine, type DashboardTaxSource } from "./posDashboardMath";

const DAY = 86_400_000;
const OPEN = "('open','submitted','bill_requested')";
const saleReviews = ["reversals", "cancelled", "merged", "voids", "complimentary", "overrides"] as const;
const eventReviews = ["reopened", "cash", "variance"] as const;
const recentOrder = "CASE WHEN s.status='paid' THEN COALESCE(s.settled_at,s.created_at) ELSE s.created_at END DESC,s.id DESC";
const reviewKinds = [...saleReviews, ...eventReviews] as const;
const saleDimensions = `JOIN branches b ON b.id=s.branch_id AND b.business_id=s.business_id
  LEFT JOIN pos_profiles p ON p.id=s.profile_id AND p.business_id=s.business_id`;
const saleJoins = "FROM sales s " + saleDimensions;
const saleFields = `s.id,s.document_number,s.business_date,s.created_at,s.settled_at,s.updated_at,s.status,
  s.branch_id,s.profile_id,b.name AS branch_name,p.name AS profile_name,s.customer_name,
  COALESCE(s.table_label,s.table_code) AS table_label,s.sale_type,${saleTypeNameSql()} AS sale_type_name,
  s.currency,s.total_minor,s.secondary_exchange_rate,s.reverses_sale_id,s.reason,
  (SELECT r.id FROM sales r WHERE r.reverses_sale_id=s.id AND r.business_id=s.business_id) AS reversed_by_sale_id`;
type SaleRow = Omit<DashboardSale, "reporting_minor" | "payment_methods"> & { secondary_exchange_rate: string; methods?: string };
type PaidRow = Pick<SaleRow, "id" | "business_date" | "currency" | "secondary_exchange_rate" | "reverses_sale_id" |
  "total_minor" | "settled_at" | "branch_id" | "branch_name" | "sale_type" | "sale_type_name"> & DashboardTaxSource & {
  subtotal_minor: number; discount_minor: number; tip_minor: number; currency_rounding_minor: number;
  guest_cover: number | null; settled_by: string | null; cashier_name: string | null; delivery_company: string | null; delivery_name: string | null };
type PaymentRow = { sale_id: string; payment_type_id: string; payment_type_name: string; currency: DashboardCurrency; amount_minor: number };
type Scope = Awaited<ReturnType<typeof dashboardScope>>;

export function dashboardDate(value: string): string {
  const date = new Date(value + "T00:00:00Z");
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value) || !Number.isFinite(date.valueOf()) || date.toISOString().slice(0, 10) !== value)
    invalid("Invalid business date");
  return value;
}
function shiftDate(value: string, days: number) { return new Date(Date.parse(value + "T00:00:00Z") + days * DAY).toISOString().slice(0, 10); }
function localDate(value: Date, timezone: string) {
  const parts = new Intl.DateTimeFormat("en-CA", { timeZone: timezone, year: "numeric", month: "2-digit", day: "2-digit" }).formatToParts(value);
  return ["year", "month", "day"].map(key => parts.find(part => part.type === key)!.value).join("-");
}
// Resolve local midnight with Intl, including DST, rather than using the browser/server timezone.
function midnight(date: string, timezone: string) {
  const target = Date.parse(date + "T00:00:00Z");
  let instant = target;
  const formatter = new Intl.DateTimeFormat("en-CA", { timeZone: timezone, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23" });
  for (let index = 0; index < 3; index++) {
    const parts = formatter.formatToParts(new Date(instant));
    const part = (key: string) => parts.find(item => item.type === key)!.value;
    const wall = Date.parse(`${part("year")}-${part("month")}-${part("day")}T${part("hour")}:${part("minute")}:${part("second")}Z`);
    instant += target - wall;
  }
  return new Date(instant).toISOString();
}
async function dashboardScope(db: D1Database, url: URL, businessId: string) {
  const business = await sql(db, "SELECT currency,timezone,selling_settings_json FROM businesses WHERE id=?", businessId)
    .first<{ currency: DashboardCurrency; timezone: string; selling_settings_json: string }>();
  if (!business) missing("Business");
  const now = new Date();
  const timezone = business.timezone || "Asia/Phnom_Penh";
  const today = localDate(now, timezone);
  const from = dashboardDate(url.searchParams.get("from") || today.slice(0, 8) + '01');
  const to = dashboardDate(url.searchParams.get("to") || (url.searchParams.has('from') ? from : today));
  const days = (Date.parse(to) - Date.parse(from)) / DAY + 1;
  if (days < 1 || days > 366) invalid("Choose a date range of 1 to 366 days");
  const comparison = choice(url.searchParams.get("comparison") || "previous", "comparison", ["previous", "week", "off"] as const);
  const previousFrom = comparison === "off" ? null : shiftDate(from, comparison === "week" ? -7 : -days);
  const previousTo = comparison === "off" ? null : shiftDate(to, comparison === "week" ? -7 : -days);
  const branch = url.searchParams.get("branch_id") || "";
  const profile = url.searchParams.get("profile_id") || "";
  if (branch) {
    recordId(branch, "branch_id");
    if (!await sql(db, "SELECT id FROM branches WHERE business_id=? AND id=?", businessId, branch).first()) missing("Branch");
  }
  if (profile) {
    recordId(profile, "profile_id");
    const found = await sql(db, "SELECT branch_id FROM pos_profiles WHERE business_id=? AND id=?", businessId, profile).first<{ branch_id: string }>();
    if (!found) missing("POS profile");
    if (branch && branch !== found.branch_id) invalid("The POS profile does not belong to the selected branch");
  }
  return { businessId, currency: business.currency, timezone, today, from, to, days, comparison, previousFrom, previousTo,
    branch, profile, now: now.toISOString(), start: midnight(from, timezone), end: midnight(shiftDate(to, 1), timezone),
    settings: JSON.parse(business.selling_settings_json) as { revenue_groups?: { id: string; name: string }[] } };
}
function filter(scope: Scope, alias = "s") {
  const clauses = [`${alias}.business_id=?`], values = [scope.businessId];
  if (scope.branch) { clauses.push(`${alias}.branch_id=?`); values.push(scope.branch); }
  if (scope.profile) { clauses.push(`${alias}.profile_id=?`); values.push(scope.profile); }
  return { where: clauses.join(" AND "), values };
}
function money(row: { currency: DashboardCurrency; secondary_exchange_rate: string }, scope: Scope, amount: number, source = row.currency) {
  return convertDashboardMoney(amount, source, scope.currency, row.currency, row.secondary_exchange_rate);
}
function saleView(row: SaleRow, scope: Scope): DashboardSale {
  const { secondary_exchange_rate: rate, methods, ...sale } = row;
  return { ...sale, reporting_minor: money(row, scope, row.total_minor), payment_methods: JSON.parse(methods || "[]") };
}
function add(map: Map<string, DashboardBreakdown>, id: string | null, name: string | null, amount: number, count = 0, quantity = 0, refunds = 0) {
  const key = id || "__unknown";
  let row = map.get(key);
  if (!row) { row = { id: key, name: name || "", net_minor: 0, count: 0, quantity: 0, refund_count: 0 }; map.set(key, row); }
  row.net_minor += amount; row.count += count; row.quantity += quantity; row.refund_count += refunds;
  row.billed_minor = (row.billed_minor || 0) + (count > 0 ? amount : 0);
  if (!Number.isSafeInteger(row.net_minor) || !Number.isSafeInteger(row.billed_minor)) invalid("Reporting totals exceed the safe monetary limit; choose a smaller period");
  return row;
}
function sorted(map: Map<string, DashboardBreakdown>) { return [...map.values()].sort((a, b) => b.net_minor - a.net_minor || a.id.localeCompare(b.id)); }
function summarize(summary: DashboardSummary, row: PaidRow, payments: PaymentRow[], scope: Scope) {
  const reverse = Boolean(row.reverses_sale_id);
  const converted = (amount: number) => money(row, scope, amount) ?? 0;
  const net = converted(row.subtotal_minor - row.discount_minor);
  if (reverse) { summary.refunds_minor -= net; summary.refund_count++; }
  else {
    summary.gross_minor += converted(row.subtotal_minor);
    // Derive converted discount from converted gross/net to preserve the sales bridge exactly.
    summary.discounts_minor += converted(row.subtotal_minor) - net;
    summary.completed_count++;
    if (row.guest_cover != null) { summary.guests += row.guest_cover; summary.covered_bills++; }
  }
  summary.net_minor += net;
  summary.tax_minor += converted(row.tax_minor);
  summary.tips_minor += converted(row.tip_minor);
  summary.currency_rounding_minor += converted(row.currency_rounding_minor);
  summary.rounding_minor += converted(row.total_minor - (row.subtotal_minor - row.discount_minor + row.tax_minor));
  let collected = 0;
  for (const payment of payments) collected += money(row, scope, payment.amount_minor, payment.currency) ?? 0;
  summary.collected_minor += collected;
  summary.conversion_rounding_minor += collected - net - converted(row.tax_minor) - converted(row.tip_minor) - converted(row.currency_rounding_minor)
    - converted(row.total_minor - (row.subtotal_minor - row.discount_minor + row.tax_minor));
  for (const value of Object.values(summary)) if (!Number.isSafeInteger(value)) invalid("Reporting totals exceed the safe monetary limit; choose a smaller period");
}
function finish(summary: DashboardSummary) {
  summary.average_minor = summary.completed_count ? roundRatio(BigInt(summary.net_minor + summary.refunds_minor), BigInt(summary.completed_count)) : 0;
  for (const value of Object.values(summary)) if (!Number.isSafeInteger(value)) invalid("Reporting totals exceed the safe monetary limit; choose a smaller period");
}

function newPaidTotals(scope: Scope) {
  const summary = emptyDashboardSummary(), previous = emptyDashboardSummary();
  const maps = { sale_types: new Map<string, DashboardBreakdown>(), payments: new Map<string, DashboardBreakdown>(),
    products: new Map<string, DashboardBreakdown>(), categories: new Map<string, DashboardBreakdown>(), revenue_groups: new Map<string, DashboardBreakdown>(),
    branches: new Map<string, DashboardBreakdown>(), cashiers: new Map<string, DashboardBreakdown>(), delivery: new Map<string, DashboardBreakdown>() };
  const previousBranches = new Map<string, DashboardBreakdown>();
  const taxes = new Map<string, DashboardReport['tax_breakdown'][number]>();
  const hourly = scope.days === 1;
  const trend: DashboardReport["trend"] = Array.from({ length: hourly ? 24 : scope.days }, (_, index) => ({
    label: hourly ? String(index).padStart(2, "0") + ":00" : shiftDate(scope.from, index), net_minor: 0, count: 0, previous_minor: 0, previous_count: 0,
  }));
  const dailyTrend: DashboardReport['trend'] = Array.from({ length: scope.days }, (_, index) => ({
    label: shiftDate(scope.from, index), net_minor: 0, count: 0, previous_minor: 0, previous_count: 0,
  }));
  return { summary, previous, maps, previousBranches, taxes, trend, dailyTrend, paidCount: 0, incomplete: 0, unknownHours: 0 };
}

function paidRange(scope: Scope, start: string, end: string) {
  const scoped = filter(scope);
  const windows = [[scope.from, scope.to]];
  if (scope.previousFrom && scope.previousTo) windows.push([scope.previousFrom, scope.previousTo]);
  const ranges = windows.map(([a, b]) => [a < start ? start : a, b > end ? end : b]).filter(([a, b]) => a <= b);
  if (!ranges.length) return null;
  return {
    where: `${scoped.where} AND s.status='paid' AND (${ranges.map(() => "s.business_date BETWEEN ? AND ?").join(" OR ")})`,
    values: [...scoped.values, ...ranges.flat()],
  };
}
type PaidRange = NonNullable<ReturnType<typeof paidRange>>;
type PaidTotals = ReturnType<typeof newPaidTotals>;

async function accumulatePaid(db: D1Database, scope: Scope, totals: PaidTotals, range: PaidRange) {
  const { summary, previous, maps, previousBranches, taxes, trend, dailyTrend } = totals;
  const { where: periodWhere, values: periodValues } = range;
  const hourly = scope.days === 1;
  const hour = new Intl.DateTimeFormat("en", { timeZone: scope.timezone, hour: "2-digit", hourCycle: "h23" });
  let cursor = "", cursorDate = "";
  while (true) {
    const rows = (await sql(db, `SELECT s.id,s.business_date,s.currency,s.secondary_exchange_rate,s.reverses_sale_id,s.total_minor,s.settled_at,
      s.branch_id,b.name AS branch_name,s.sale_type,${saleTypeNameSql()} AS sale_type_name,
      s.subtotal_minor,s.discount_minor,s.tax_minor,s.tip_minor,s.currency_rounding_minor,s.guest_cover,
      s.tax_1_amount,s.tax_2_amount,s.tax_3_amount,s.tax_rule_json,s.tax_rate_bps,
      s.settled_by,(SELECT display_name FROM users WHERE id=s.settled_by) AS cashier_name,s.delivery_company,
      ${deliveryCompanyNameSql()} AS delivery_name FROM sales s JOIN branches b ON b.business_id=s.business_id AND b.id=s.branch_id
      WHERE ${periodWhere} AND (s.business_date,s.id)>(?,?)
      ORDER BY s.business_date,s.id LIMIT 500`, ...periodValues, cursorDate, cursor).all<PaidRow>()).results;
    if (!rows.length) break;
    totals.paidCount += rows.length;
    checkDashboardSize(totals.paidCount);
    const ids = JSON.stringify(rows.map(row => row.id));
    const currentIds = JSON.stringify(rows.filter(row => row.business_date >= scope.from && row.business_date <= scope.to).map(row => row.id));
    const [paymentResult, lineResult] = await db.batch([
      sql(db, `SELECT sale_id,payment_type_id,payment_type_name,currency,SUM(amount_minor) AS amount_minor FROM active_sale_payments
        WHERE sale_id IN (SELECT value FROM json_each(?)) GROUP BY sale_id,payment_type_id,payment_type_name,currency`, ids),
      sql(db, `SELECT id,sale_id,line_number,product_id,product_name,portion_id,portion_name,category_id,category_name,revenue_group,
        quantity,subtotal_minor,discount_minor,allow_discount,discount_bps FROM sale_products
        WHERE sale_id IN (SELECT value FROM json_each(?)) AND status<>'void' ORDER BY sale_id,line_number,id`, currentIds),
    ]);
    const paymentsBySale = new Map<string, PaymentRow[]>(), linesBySale = new Map<string, DashboardLine[]>();
    for (const p of paymentResult.results as PaymentRow[]) { const values = paymentsBySale.get(p.sale_id) || []; values.push(p); paymentsBySale.set(p.sale_id, values); }
    for (const line of lineResult.results as DashboardLine[]) { const values = linesBySale.get(line.sale_id) || []; values.push(line); linesBySale.set(line.sale_id, values); }
    for (const row of rows) {
      const current = row.business_date >= scope.from && row.business_date <= scope.to;
      const prior = scope.previousFrom != null && row.business_date >= scope.previousFrom && row.business_date <= scope.previousTo!;
      const payments = paymentsBySale.get(row.id) || [];
      const reverse = Boolean(row.reverses_sale_id), bills = reverse ? 0 : 1, refunds = reverse ? 1 : 0;
      const net = money(row, scope, row.subtotal_minor - row.discount_minor);
      if (net === null || payments.some(p => money(row, scope, p.amount_minor, p.currency) === null)) totals.incomplete++;
      if (current) summarize(summary, row, payments, scope);
      if (prior) summarize(previous, row, payments, scope);
      const at = row.settled_at;
      const hourIndex = at && Number.isFinite(Date.parse(at)) ? Number(hour.format(new Date(at))) : null;
      if (hourly && hourIndex === null) totals.unknownHours++;
      for (const isPrevious of [false, true]) {
        if (isPrevious ? !prior : !current) continue;
        const dayIndex = (Date.parse(row.business_date) - Date.parse(isPrevious ? scope.previousFrom! : scope.from)) / DAY;
        dailyTrend[dayIndex][isPrevious ? 'previous_minor' : 'net_minor'] += net ?? 0;
        dailyTrend[dayIndex][isPrevious ? 'previous_count' : 'count'] += bills;
        const index = hourly ? hourIndex : (Date.parse(row.business_date) - Date.parse(isPrevious ? scope.previousFrom! : scope.from)) / DAY;
        if (index !== null && trend[index]) {
          trend[index][isPrevious ? "previous_minor" : "net_minor"] += net ?? 0;
          trend[index][isPrevious ? "previous_count" : "count"] += bills;
        }
      }
      if (prior) add(previousBranches, row.branch_id, row.branch_name, net ?? 0, bills);
      if (!current) continue;
      for (const tax of dashboardTaxes(row, value => money(row, scope, value))) {
        const key = JSON.stringify([tax.name, tax.rate, tax.name ? null : tax.slot]);
        const existing = taxes.get(key);
        if (existing) existing.amount_minor += tax.amount_minor; else taxes.set(key, tax);
        if (!Number.isSafeInteger(taxes.get(key)!.amount_minor)) invalid("Reporting totals exceed the safe monetary limit; choose a smaller period");
      }
      add(maps.sale_types, row.sale_type, row.sale_type_name, net ?? 0, bills, 0, refunds);
      add(maps.branches, row.branch_id, row.branch_name, net ?? 0, bills, 0, refunds);
      add(maps.cashiers, row.settled_by, row.cashier_name, net ?? 0, bills, 0, refunds);
      if (row.delivery_company) add(maps.delivery, row.delivery_company, row.delivery_name, net ?? 0, bills, 0, refunds);
      for (const p of payments) {
        const payment = add(maps.payments, p.payment_type_id, p.payment_type_name, money(row, scope, p.amount_minor, p.currency) ?? 0);
        payment.original ??= [];
        let original = payment.original.find(value => value.currency === p.currency);
        if (!original) { original = { currency: p.currency, amount_minor: 0 }; payment.original.push(original); }
        original.amount_minor += p.amount_minor;
      }
      const lines = linesBySale.get(row.id) || [];
      const nativeAmounts = allocateDashboardNet(lines, row.discount_minor);
      const amounts = convertDashboardLines(nativeAmounts, value => money(row, scope, value));
      lines.forEach((line, index) => {
        const amount = amounts?.[index] ?? 0;
        const quantity = Math.round(line.quantity * 1000);
        add(maps.products, JSON.stringify([line.product_id, line.portion_id]), [line.product_name, line.portion_name].filter(Boolean).join(" · "), amount, 0, quantity);
        add(maps.categories, line.category_id, line.category_name, amount, 0, quantity);
        add(maps.revenue_groups, line.revenue_group, scope.settings.revenue_groups?.find(g => g.id === line.revenue_group)?.name || line.revenue_group, amount, 0, quantity);
      });
      const adjustment = (net ?? 0) - (amounts?.reduce((sum, amount) => sum + amount, 0) ?? 0);
      if (adjustment) for (const key of ["products", "categories", "revenue_groups"] as const) add(maps[key], "__adjustment", "", adjustment);
    }
    cursor = rows[rows.length - 1].id;
    cursorDate = rows[rows.length - 1].business_date;
    if (rows.length < 500) break;
  }
}

function snapshotPaid({ maps, previousBranches, taxes, ...values }: PaidTotals) {
  return { ...values, groups: (Object.keys(maps) as (keyof typeof maps)[]).map(key => ({ key, rows: [...maps[key].values()] })),
    previousBranches: [...previousBranches.values()], taxes: [...taxes.entries()] };
}

export async function readPosDashboard(db: D1Database, url: URL, businessId: string) {
  const scope = await dashboardScope(db, url, businessId);
  const scoped = filter(scope);
  const start = scope.previousFrom ?? scope.from;
  const through = scope.to < scope.today ? scope.to : shiftDate(scope.today, -1);
  const history = paidRange(scope, start, through);
  const current = paidRange(scope, scope.today, scope.to);
  const totals = newPaidTotals(scope);
  // A completed prefix can include both the selected period and its comparison.
  // Preserve unrounded totals and all product candidates until current sales are included.
  const generation = history ? await reportToken(db, businessId, through) : null;
  const fingerprint = () => current ? sql(db, `SELECT COUNT(*) AS count,COALESCE(SUM(s.revision),0) AS revision,
    COALESCE(SUM(s.rowid),0) AS identities,MAX(s.updated_at) AS updated FROM sales s WHERE ${current.where}`, ...current.values)
    .first<{ count: number; revision: number; identities: number; updated: string | null }>() : null;
  const before = await fingerprint();
  if (history) {
    const { data } = await cachedReportData(db, url, businessId,
      ["dashboard-paid-v1", scope.from, scope.to, scope.comparison, scope.branch, scope.profile, through,
        scope.currency, scope.timezone, scope.settings.revenue_groups], async () => {
        const past = newPaidTotals(scope);
        const count = await sql(db, `SELECT count(*) AS count FROM sales s WHERE ${history.where}`, ...history.values).first<number>("count");
        checkDashboardSize(count ?? 0);
        await accumulatePaid(db, scope, past, history);
        return snapshotPaid(past);
      }, undefined, async () => generation);
    const { groups, previousBranches, taxes, ...values } = data;
    Object.assign(totals, values);
    for (const { key, rows } of groups) for (const row of rows) totals.maps[key].set(row.id, row);
    for (const row of previousBranches) totals.previousBranches.set(row.id, row);
    for (const [key, row] of taxes) totals.taxes.set(key, row);
  }
  checkDashboardSize(totals.paidCount + (before?.count ?? 0));
  if (current) await accumulatePaid(db, scope, totals, current);
  const { summary, previous, maps, previousBranches, taxes, trend, dailyTrend, incomplete, unknownHours } = totals;
  finish(summary); finish(previous);
  for (const row of maps.branches.values()) row.previous_minor = previousBranches.get(row.id)?.net_minor || 0;
  for (const [id, row] of previousBranches) if (!maps.branches.has(id)) maps.branches.set(id, { ...row, net_minor: 0, count: 0, billed_minor: 0, previous_minor: row.net_minor });
  for (const key of ["products", "categories", "revenue_groups"] as const) for (const row of maps[key].values()) row.quantity /= 1000;

  const ranges: Awaited<ReturnType<typeof saleActivity>>[] = [];
  if (scope.from <= through) ranges.push((await cachedReportData(db, url, businessId,
    ["dashboard-sale-activity-v1", scope.from, through, scope.branch, scope.profile],
    () => saleActivity(db, { ...scope, to: through }), undefined, async () => generation)).data);
  if (scope.to >= scope.today) ranges.push(await saleActivity(db, { ...scope, from: scope.from < scope.today ? scope.today : scope.from }));
  const recentIds = ranges.flatMap(range => range.ids);
  const directory = await cachedOperationDirectory(db, url, businessId);
  const [oldest, openBalances, tables, shifts, recent, ...controls] = await db.batch<Record<string, unknown>>([
    sql(db, `SELECT ${saleFields} FROM sales s INDEXED BY idx_pos_open_bill_branch ${saleDimensions}
      WHERE ${scoped.where} AND s.status IN ${OPEN} ORDER BY s.created_at,s.id LIMIT 10`, ...scoped.values),
    sql(db, `SELECT s.table_id,s.status,s.currency,s.secondary_exchange_rate,1 AS count,s.total_minor AS amount_minor
      FROM sales s INDEXED BY idx_pos_open_bill_branch WHERE ${scoped.where} AND s.status IN ${OPEN}`, ...scoped.values),
    sql(db, `SELECT COUNT(*) AS count FROM restaurant_tables t WHERE t.business_id=? AND t.is_active=1 AND (?='' OR t.branch_id=?)
      AND (?='' OR EXISTS(SELECT 1 FROM pos_profiles p WHERE p.id=? AND p.business_id=t.business_id AND p.branch_id=t.branch_id
        AND COALESCE(json_extract(p.config_json,'$.table_mode'),'optional')<>'disabled'
        AND (json_type(p.config_json,'$.table_group_ids') IS NULL OR json_type(p.config_json,'$.table_group_ids')='null'
          OR t.group_id IN (SELECT value FROM json_each(p.config_json,'$.table_group_ids')))))`, businessId, scope.branch, scope.branch, scope.profile, scope.profile),
    sql(db, `SELECT s.id,s.document_number,b.name AS branch_name,p.name AS profile_name,u.display_name AS cashier,s.opened_at
      FROM cashier_shifts s JOIN branches b ON b.id=s.branch_id JOIN pos_profiles p ON p.id=s.profile_id LEFT JOIN users u ON u.id=s.opened_by
      WHERE ${scoped.where} AND s.closed_at IS NULL ORDER BY s.opened_at,s.id`, ...scoped.values),
    sql(db, `SELECT ${saleFields},(SELECT json_group_array(DISTINCT payment_type_name) FROM active_sale_payments a WHERE a.sale_id=s.id) AS methods
      ${saleJoins} WHERE ${scoped.where} AND s.id IN (SELECT value FROM json_each(?))
      ORDER BY ${recentOrder} LIMIT 10`, ...scoped.values, JSON.stringify(recentIds)),
    ...eventReviews.map(kind => countReview(db, scope, kind)),
  ]);
  const liveStatuses = new Map<string, { status: string; count: number; amount_minor: number }>();
  let liveIncomplete = 0;
  const occupied = new Set<string>();
  for (const row of openBalances.results as { table_id: string | null; status: string; currency: DashboardCurrency; secondary_exchange_rate: string; count: number; amount_minor: number }[]) {
    if (row.table_id !== null) occupied.add(row.table_id);
    const status = liveStatuses.get(row.status) || { status: row.status, count: 0, amount_minor: 0 };
    const converted = money(row, scope, row.amount_minor);
    if (converted === null) liveIncomplete += row.count;
    status.count += row.count; status.amount_minor += converted ?? 0; liveStatuses.set(row.status, status);
  }
  const live = [...liveStatuses.values()];
  const report: DashboardReport = {
    meta: { generated_at: scope.now, timezone: scope.timezone, currency: scope.currency, today: scope.today, from: scope.from, to: scope.to,
      comparison: scope.comparison, previous_from: scope.previousFrom, previous_to: scope.previousTo, branch_id: scope.branch, profile_id: scope.profile,
      incomplete_sales: incomplete, unknown_hours: unknownHours },
    options: directory.data,
    summary, previous: scope.comparison === "off" ? null : previous, trend, daily_trend: dailyTrend,
    tax_breakdown: [...taxes.values()].sort((a, b) => (a.slot ?? 4) - (b.slot ?? 4) || a.name.localeCompare(b.name) || (a.rate ?? -1) - (b.rate ?? -1)),
    breakdowns: { ...Object.fromEntries(Object.entries(maps).map(([key, map]) => [key, sorted(map)])),
      products: sorted(maps.products).slice(0, 10), products_by_quantity: [...maps.products.values()].filter(row => row.id !== "__adjustment").sort((a, b) => b.quantity - a.quantity || a.id.localeCompare(b.id)).slice(0, 10),
    } as DashboardReport["breakdowns"],
    live: { open_count: live.reduce((sum, row) => sum + row.count, 0), outstanding_minor: live.reduce((sum, row) => sum + row.amount_minor, 0),
      incomplete_sales: liveIncomplete, occupied_tables: occupied.size, total_tables: Number(tables.results[0].count),
      statuses: live, oldest: (oldest.results as SaleRow[]).map(row => saleView(row, scope)), shifts: shifts.results as DashboardReport["live"]["shifts"] },
    controls: Object.fromEntries([
      ...saleReviews.map((key, index) => [key, ranges.reduce((sum, range) => sum + range.counts[index], 0)]),
      ...eventReviews.map((key, index) => [key, Number(controls[index].results[0].count)]),
    ]) as DashboardReport["controls"],
    recent: (recent.results as SaleRow[]).map(row => saleView(row, scope)),
  };
  // Do not publish a mixture of revisions if checkout/reopen/import occurred during the paged read.
  if (JSON.stringify(before) !== JSON.stringify(await fingerprint()) ||
      (history && generation !== await reportToken(db, businessId, through)))
    conflict("Sales changed while preparing this report. Refresh to see the latest figures.", "DASHBOARD_CHANGED");
  return respond(report);
}

function checkDashboardSize(count: number) {
  if (count > 50_000) invalid("This report exceeds 50,000 paid records. Choose a smaller period or a branch/register");
}

function countReview(db: D1Database, scope: Scope, kind: DashboardReviewKind) {
  const { query, values } = reviewQuery(scope, kind);
  return sql(db, `SELECT COUNT(*) AS count FROM (${query})`, ...values);
}

async function saleActivity(db: D1Database, scope: Scope) {
  const scoped = filter(scope);
  const [recent, ...counts] = await db.batch<Record<string, unknown>>([
    sql(db, `SELECT s.id FROM sales s WHERE ${scoped.where} AND s.business_date BETWEEN ? AND ?
      ORDER BY ${recentOrder} LIMIT 10`, ...scoped.values, scope.from, scope.to),
    ...saleReviews.map(kind => countReview(db, scope, kind)),
  ]);
  return { ids: recent.results.map(row => String(row.id)), counts: counts.map(result => Number(result.results[0].count)) };
}

function reviewQuery(scope: Scope, kind: DashboardReviewKind) {
  const scoped = filter(scope);
  const selected = `${scoped.where} AND s.business_date BETWEEN ? AND ?`;
  const values: unknown[] = [...scoped.values, scope.from, scope.to];
  const ref = "COALESCE(s.document_number,s.id)";
  const names = "b.name AS branch_name,p.name AS profile_name";
  const actor = "(SELECT display_name FROM users WHERE id=s.updated_by) AS actor";
  const core = `s.id AS sale_id,${ref} AS reference,${names}`;
  if (["reversals", "cancelled", "merged"].includes(kind)) {
    const condition = kind === "reversals" ? "s.status='paid' AND s.reverses_sale_id IS NOT NULL" : `s.status='cancelled' AND ${kind === "merged" ? "" : "NOT "}(COALESCE(s.reason,'') LIKE 'Merge bill into %')`;
    return { query: `SELECT s.id,${core},COALESCE(s.settled_at,s.updated_at) AS at,${actor},s.reason,NULL AS name,s.currency,s.total_minor AS amount_minor ${saleJoins} WHERE ${selected} AND ${condition}`, values };
  }
  if (["voids", "complimentary", "overrides"].includes(kind)) {
    const condition = kind === "voids" ? "l.status='void'" : `l.status<>'void' AND s.status<>'cancelled' AND s.reverses_sale_id IS NULL AND ${kind === "complimentary" ? "l.is_free=1" : "l.base_price_override_minor IS NOT NULL"}`;
    const reason = kind === "voids" ? "l.void_reason" : kind === "complimentary" ? "l.free_reason" : "l.price_change_reason";
    return { query: `SELECT l.id,${core},s.updated_at AS at,${actor},${reason} AS reason,l.product_name AS name,s.currency,
      ${kind === "complimentary" ? "NULL" : "l.total_minor"} AS amount_minor
      FROM sales s INDEXED BY idx_pos_dashboard_sales ${saleDimensions}
      CROSS JOIN sale_products l INDEXED BY idx_sale_line_key ON l.sale_id=s.id
      WHERE ${selected} AND ${condition}`, values };
  }
  if (kind === "reopened") return { query: `SELECT r.sale_id||':'||r.paid_revision AS id,${core},r.reopened_at AS at,
    (SELECT display_name FROM users WHERE id=r.reopened_by) AS actor,r.reason,NULL AS name,s.currency,NULL AS amount_minor
    FROM pos_sale_reopens r CROSS JOIN sales s ON s.id=r.sale_id ${saleDimensions}
    WHERE ${scoped.where} AND julianday(r.reopened_at)>=julianday(?) AND julianday(r.reopened_at)<julianday(?)`, values: [...scoped.values, scope.start, scope.end] };
  const shifts = `FROM cashier_shifts s JOIN branches b ON b.id=s.branch_id JOIN pos_profiles p ON p.id=s.profile_id`;
  if (kind === "cash") return { query: `SELECT f.id,NULL AS sale_id,${ref} AS reference,${names},f.created_at AS at,
    (SELECT display_name FROM users WHERE id=f.created_by) AS actor,f.reason,f.kind AS name,f.currency,f.amount_minor
    ${shifts} JOIN cash_floats f ON f.shift_id=s.id WHERE ${scoped.where} AND f.kind<>'opening'
    AND julianday(f.created_at)>=julianday(?) AND julianday(f.created_at)<julianday(?)`, values: [...scoped.values, scope.start, scope.end] };
  return { query: `SELECT s.id||':'||c.payment_type_id||':'||c.currency AS id,NULL AS sale_id,${ref} AS reference,${names},s.closed_at AS at,
    (SELECT display_name FROM users WHERE id=s.closed_by) AS actor,c.note AS reason,c.payment_type_name AS name,c.currency,
    c.variance_minor AS amount_minor,c.expected_minor,c.declared_minor ${shifts} JOIN cashier_shift_closing_counts c ON c.shift_id=s.id
    WHERE ${scoped.where} AND s.closed_at IS NOT NULL AND c.variance_minor<>0 AND julianday(s.closed_at)>=julianday(?) AND julianday(s.closed_at)<julianday(?)`, values: [...scoped.values, scope.start, scope.end] };
}
export async function readDashboardReview(db: D1Database, url: URL, businessId: string) {
  const scope = await dashboardScope(db, url, businessId);
  const kind = choice(url.searchParams.get("kind"), "kind", reviewKinds);
  const query = reviewQuery(scope, kind);
  const { page, limit, offset } = pagination(url);
  const [rows, count] = await db.batch<Record<string, unknown>>([
    sql(db, `SELECT * FROM (${query.query}) ORDER BY at DESC,id DESC LIMIT ? OFFSET ?`, ...query.values, limit, offset),
    sql(db, `SELECT COUNT(*) AS count FROM (${query.query})`, ...query.values),
  ]);
  const total = Number(count.results[0].count);
  return respond({ rows: rows.results as DashboardReviewRow[], total, page, page_size: limit, has_more: offset + rows.results.length < total });
}
export async function readDashboardSale(db: D1Database, url: URL, businessId: string, id: string) {
  recordId(id, "sale_id");
  const scope = await dashboardScope(db, url, businessId);
  const scoped = filter(scope);
  const row = await sql(db, `SELECT ${saleFields},s.subtotal_minor,s.discount_minor,s.tax_minor,s.tip_minor,s.currency_rounding_minor,s.guest_cover,s.note,
    (SELECT display_name FROM users WHERE id=s.settled_by) AS settled_by_name ${saleJoins} WHERE ${scoped.where} AND s.id=?`, ...scoped.values, id)
    .first<SaleRow & DashboardDetail["sale"]>();
  if (!row) missing("Sale");
  const [lines, payments, reopens] = await db.batch([
    sql(db, `SELECT id,product_name,portion_name,quantity,subtotal_minor,discount_minor,total_minor,status,void_reason FROM sale_products WHERE sale_id=? ORDER BY line_number,id`, id),
    sql(db, `SELECT id,payment_type_name,currency,amount_minor,entry_type,reference FROM active_sale_payments WHERE sale_id=? ORDER BY line_number,id`, id),
    sql(db, `SELECT r.reopened_at,u.display_name AS reopened_by_name,r.reason FROM pos_sale_reopens r LEFT JOIN users u ON u.id=r.reopened_by WHERE r.sale_id=? ORDER BY r.reopened_at DESC`, id),
  ]);
  return respond({ sale: { ...row, ...saleView(row, scope), secondary_exchange_rate: row.secondary_exchange_rate,
    reporting_payable_minor: money(row, scope, row.total_minor + row.tip_minor + row.currency_rounding_minor) }, lines: lines.results, payments: payments.results, reopens: reopens.results });
}
