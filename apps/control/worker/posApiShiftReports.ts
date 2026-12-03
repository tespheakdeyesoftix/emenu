import { pageOf, requireManager, respond, sql } from "./posApiCore";

import { allocateDashboardNet, type DashboardLine } from "./posDashboardMath";

type PeriodReportContext = { db: D1Database; now: string; identity: { role: string } };

export const registerManager = (role: string) => role === "manager" || role === "owner";

export function shiftNameColumns(alias: string) {
  return `(SELECT display_name FROM users WHERE id=${alias}.opened_by) AS opened_by_name,
    (SELECT display_name FROM users WHERE id=${alias}.closed_by) AS closed_by_name`;
}

function saleTotals(context: PeriodReportContext, column: "shift_id" | "working_day_id", id: string) {
  return sql(context.db,
    `SELECT currency,secondary_exchange_rate AS exchange_rate,sum(total_minor) AS amount_minor,sum(tip_minor) AS tip_minor,sum(currency_rounding_minor) AS currency_rounding_minor,
      sum(CASE WHEN reverses_sale_id IS NULL THEN 1 ELSE 0 END) AS paid_bills,
      sum(CASE WHEN reverses_sale_id IS NULL THEN coalesce(guest_cover,0) ELSE 0 END) AS guests,
      sum(CASE WHEN reverses_sale_id IS NULL THEN total_minor ELSE 0 END) AS billed_minor,
      sum(CASE WHEN reverses_sale_id IS NOT NULL THEN -total_minor ELSE 0 END) AS refunds_minor,
      sum(CASE WHEN reverses_sale_id IS NOT NULL THEN 1 ELSE 0 END) AS refund_count,
      sum(subtotal_minor) AS subtotal_minor,sum(discount_minor) AS discount_minor,sum(tax_minor) AS tax_minor
    FROM sales WHERE ${column}=? AND status='paid' GROUP BY currency,secondary_exchange_rate`, id);
}

function periodTaxes(context: PeriodReportContext, column: "shift_id" | "working_day_id", id: string) {
  return sql(context.db, `SELECT currency,secondary_exchange_rate AS exchange_rate,tax_rule_json,tax_rate_bps,
      sum(tax_minor) AS tax_minor,sum(tax_1_amount) AS tax_1_amount,
      sum(tax_2_amount) AS tax_2_amount,sum(tax_3_amount) AS tax_3_amount
    FROM sales WHERE ${column}=? AND status='paid'
    GROUP BY currency,secondary_exchange_rate,tax_rule_json,tax_rate_bps,
      (tax_minor=tax_1_amount+tax_2_amount+tax_3_amount)
    ORDER BY currency,secondary_exchange_rate,tax_rule_json,tax_rate_bps`, id);
}

function taxRows(result: D1Result<Record<string, unknown>>) {
  return result.results.map(({ tax_rule_json, ...row }) => ({
    ...row, tax_rule: tax_rule_json ? JSON.parse(String(tax_rule_json)) : null,
  }));
}

function reportBills(context: PeriodReportContext, column: "shift_id" | "working_day_id", id: string) {
  const shift = column === "shift_id";
  const mergedTarget = `CASE
    WHEN s.reason LIKE 'Merge bill into %' THEN substr(s.reason,length('Merge bill into ')+1)
    WHEN s.reason LIKE 'Merged back into %' THEN substr(s.reason,length('Merged back into ')+1)
    WHEN s.reason LIKE 'Merged into %' THEN substr(s.reason,length('Merged into ')+1) END`;
  const fields = `s.id,s.document_number,s.currency,s.total_minor,s.discount_minor,s.tip_minor,s.currency_rounding_minor,COALESCE(s.table_label,s.table_code) AS table_label,
    s.reverses_sale_id,s.reason,${mergedTarget} AS merged_into_bill_id,
    (SELECT target.document_number FROM sales target WHERE target.id=(${mergedTarget})
      AND target.business_id=s.business_id AND target.branch_id=s.branch_id AND target.profile_id=s.profile_id) AS merged_into_document_number`;
  // A carried-over bill belongs to the period in which the cashier voided it.
  return sql(context.db, `SELECT ${fields},s.status,COALESCE(s.settled_at,s.created_at) AS at
    FROM sales s WHERE s.${column}=? AND s.status='paid'
    UNION ALL
    SELECT ${fields},s.status,s.updated_at AS at FROM ${shift ? "cashier_shifts" : "working_days"} p
    JOIN sales s ON s.business_id=p.business_id AND s.branch_id=p.branch_id
      ${shift ? "AND s.profile_id=p.profile_id" : ""}
    WHERE p.id=? AND s.status='cancelled' AND julianday(s.updated_at)>=julianday(p.opened_at)
      AND (p.closed_at IS NULL OR julianday(s.updated_at)<julianday(p.closed_at))
      AND julianday(s.updated_at)<=julianday(?)`, id, id, context.now);
}

async function reportRevenue(context: PeriodReportContext, column: "shift_id" | "working_day_id", id: string) {
  const [sales, lines] = await Promise.all([
    sql(context.db, `SELECT id,currency,subtotal_minor,discount_minor FROM sales
      WHERE ${column}=? AND status='paid' ORDER BY id`, id)
      .all<{ id: string; currency: string; subtotal_minor: number; discount_minor: number }>(),
    sql(context.db, `SELECT l.*,
      coalesce((SELECT json_extract(g.value,'$.name') FROM json_each(b.selling_settings_json,'$.revenue_groups') g
        WHERE json_extract(g.value,'$.id')=l.revenue_group),
        CASE WHEN l.revenue_group='general' THEN 'General' ELSE l.revenue_group END) AS revenue_group_name
      FROM sales s JOIN sale_products l ON l.sale_id=s.id JOIN businesses b ON b.id=s.business_id
      WHERE s.${column}=? AND s.status='paid' AND l.status<>'void'
      ORDER BY l.sale_id,l.line_number,l.id`, id)
      .all<DashboardLine & { revenue_group_name: string | null }>(),
  ]);
  const bySale = new Map<string, (typeof lines.results)>();
  for (const line of lines.results) {
    const rows = bySale.get(line.sale_id) ?? [];
    rows.push(line);
    bySale.set(line.sale_id, rows);
  }
  const groups = new Map<string, { currency: string; revenue_group: string; name: string | null; amount_minor: number }>();
  function add(currency: string, group: string, name: string | null, amount: number) {
    const key = JSON.stringify([currency, group]);
    const row = groups.get(key) ?? { currency, revenue_group: group, name, amount_minor: 0 };
    row.amount_minor += amount;
    groups.set(key, row);
  }
  for (const sale of sales.results) {
    const items = bySale.get(sale.id) ?? [];
    const net = allocateDashboardNet(items, sale.discount_minor);
    items.forEach((line, index) => add(sale.currency, line.revenue_group || '__unassigned', line.revenue_group_name, net[index]));
    const remainder = sale.subtotal_minor - sale.discount_minor - net.reduce((sum, amount) => sum + amount, 0);
    if (remainder || !items.length) add(sale.currency, '__adjustment', null, remainder);
  }
  return [...groups.values()].sort((a, b) => a.currency.localeCompare(b.currency) ||
    (a.name ?? a.revenue_group).localeCompare(b.name ?? b.revenue_group));
}

function reportProducts(context: PeriodReportContext, column: "shift_id" | "working_day_id", id: string) {
  return sql(context.db, `SELECT s.currency,l.category_id,max(l.category_name) AS category_name,
      l.product_id,max(l.product_name) AS product_name,l.portion_id,max(l.portion_name) AS portion_name,
      max(l.modifiers_json) AS modifiers_json,sum(CAST(round(l.quantity*1000) AS INTEGER)) AS quantity_units,
      sum(l.subtotal_minor) AS subtotal_minor
    FROM sales s JOIN sale_products l ON l.sale_id=s.id
    WHERE s.${column}=? AND s.status='paid' AND l.status<>'void'
    GROUP BY s.currency,l.category_id,l.product_id,l.portion_id,
      (SELECT json_group_array(json_extract(m.value,'$.id') ORDER BY json_extract(m.value,'$.id'))
       FROM json_each(l.modifiers_json) m)`, id);
}

function productRows(result?: D1Result<Record<string, unknown>>) {
  return result?.results.map(({ modifiers_json, ...row }) => ({
    ...row, modifiers: JSON.parse(String(modifiers_json)),
  }));
}

function periodPayments(context: PeriodReportContext, column: "shift_id" | "working_day_id", id: string) {
  return sql(context.db,
    `SELECT p.payment_type_id,max(p.payment_type_name) AS payment_type_name,p.payment_kind,p.currency,
      sum(p.amount_minor) AS amount_minor,
      sum(CASE WHEN s.reverses_sale_id IS NULL THEN p.amount_minor ELSE 0 END) AS payments_minor,
      sum(CASE WHEN s.reverses_sale_id IS NOT NULL THEN p.amount_minor ELSE 0 END) AS reversals_minor
    FROM sales s JOIN active_sale_payments p ON p.sale_id=s.id
    WHERE s.${column}=? AND s.status='paid'
    GROUP BY p.payment_type_id,p.payment_kind,p.currency ORDER BY p.payment_type_id,p.currency`, id);
}

export async function shiftSummary(context: PeriodReportContext, id: string, includeBills: boolean, includeProducts: boolean, drawerCounts?: D1PreparedStatement) {
  const results = await context.db.batch<Record<string, unknown>>([
    saleTotals(context, "shift_id", id),
    periodTaxes(context, "shift_id", id),
    periodPayments(context, "shift_id", id),
    sql(context.db,
      `SELECT currency,kind,sum(amount_minor) AS amount_minor FROM cash_floats
      WHERE shift_id=? GROUP BY currency,kind`, id),
    sql(context.db,
      `SELECT f.*,u.display_name AS created_by_name FROM cash_floats f
      LEFT JOIN users u ON u.id=f.created_by WHERE f.shift_id=? AND f.kind<>'opening'
      ORDER BY f.created_at DESC,f.id DESC LIMIT 10`, id),
    ...(drawerCounts == null ? [] : [drawerCounts]),
    ...(includeBills ? [reportBills(context, "shift_id", id)] : []),
    ...(includeProducts ? [reportProducts(context, "shift_id", id)] : []),
  ]);
  const products = includeProducts ? productRows(results.pop()) : undefined;
  const billRows = includeBills ? results.pop()!.results : undefined;
  const [sales, taxes, payments, cash, activity, drawer] = results;
  return {
    bill_rows: billRows,
    ...(includeBills ? { revenue_rows: await reportRevenue(context, "shift_id", id) } : {}),
    product_rows: products,
    sales: sales.results,
    tax_rows: taxRows(taxes),
    payments: payments.results,
    cash: cash.results.filter((row) => row.kind !== "opening" || registerManager(context.identity.role)),
    movements: activity.results,
    drawer_counts: drawer?.results ?? [],
  };
}

export async function daySummary(context: PeriodReportContext, id: string, includeBills: boolean, includeProducts: boolean) {
  requireManager(context.identity.role);
  const db = context.db;
  const results = await db.batch<Record<string, unknown>>([
    saleTotals(context, "working_day_id", id),
    periodTaxes(context, "working_day_id", id),
    periodPayments(context, "working_day_id", id),
    sql(db, `SELECT f.currency,f.kind,sum(f.amount_minor) AS amount_minor FROM cash_floats f
      JOIN cashier_shifts s ON s.id=f.shift_id WHERE s.working_day_id=? GROUP BY f.currency,f.kind`, id),
    sql(db,
      `SELECT s.id,s.profile_id,p.name AS profile_name,s.opened_at,s.closed_at,s.opened_by,s.closed_by,
        ${shiftNameColumns("s")}
      FROM cashier_shifts s JOIN pos_profiles p ON p.id=s.profile_id
      WHERE s.working_day_id=? ORDER BY s.opened_at,s.id`, id),
    sql(db,
      `SELECT s.id,s.profile_id,p.name AS profile_name,s.table_code,s.table_label,
        s.currency,s.total_minor,s.customer_name FROM sales s
      JOIN pos_profiles p ON p.id=s.profile_id WHERE s.working_day_id=? AND s.status IN ('open','submitted','bill_requested')
      ORDER BY p.name,s.id`, id),
    sql(db,
      `SELECT c.* FROM cashier_shift_closing_counts c
      JOIN cashier_shifts s ON s.id=c.shift_id WHERE s.working_day_id=?
      ORDER BY s.opened_at,s.id,c.payment_type_id,c.currency`, id),
    sql(db, `SELECT profile_id FROM sales WHERE working_day_id=? AND status='paid' GROUP BY profile_id`, id),
    ...(includeBills ? [reportBills(context, "working_day_id", id)] : []),
    ...(includeProducts ? [reportProducts(context, "working_day_id", id)] : []),
  ]);
  const products = includeProducts ? productRows(results.pop()) : undefined;
  const [sales, taxes, payments, cash, shifts, bills, counts, registers, detail] = results;
  return {
    bill_rows: detail?.results,
    ...(includeBills ? { revenue_rows: await reportRevenue(context, "working_day_id", id) } : {}),
    profile_names: (await sql(db, `SELECT DISTINCT p.name FROM pos_profiles p WHERE
      EXISTS (SELECT 1 FROM sales s WHERE s.profile_id=p.id AND s.working_day_id=?)
      OR EXISTS (SELECT 1 FROM cashier_shifts h WHERE h.profile_id=p.id AND h.working_day_id=?)
      ORDER BY p.name`, id, id).all<{ name: string }>()).results.map(row => row.name),
    product_rows: products,
    sales: sales.results,
    tax_rows: taxRows(taxes),
    shifts: shifts.results,
    payments: payments.results,
    cash: cash.results,
    closing_counts: counts.results,
    open_bills: bills.results,
    register_count: new Set([...shifts.results, ...bills.results, ...registers.results].map((row) => row.profile_id)).size,
    discrepancies: counts.results.filter((row) => row.variance_minor !== 0),
  };
}

export async function readShiftAudit(db: D1Database, url: URL, businessId: string) {
  return respond(await pageOf(db, url, "events", `
    WITH lifecycle AS MATERIALIZED (
      SELECT id||':open' AS id,'open_day' AS action,opened_at AS occurred_at,opened_by AS actor_id,
        branch_id,NULL AS profile_id,id AS reference,NULL AS reason,NULL AS reason_code,
        NULL AS currency,NULL AS amount_minor,NULL AS counts_json,NULL AS original_actor_id
      FROM working_days WHERE business_id=?1
      UNION ALL SELECT id||':close','close_day',closed_at,closed_by,branch_id,NULL,id,NULL,NULL,NULL,NULL,NULL,NULL
      FROM working_days WHERE business_id=?1 AND closed_at IS NOT NULL
      UNION ALL SELECT id||':open','open_shift',opened_at,opened_by,branch_id,profile_id,id,NULL,NULL,NULL,NULL,NULL,NULL
      FROM cashier_shifts WHERE business_id=?1
      UNION ALL SELECT s.id||':close','close_shift',s.closed_at,s.closed_by,s.branch_id,s.profile_id,s.id,NULL,NULL,NULL,NULL,
        (SELECT json_group_array(json_object('payment_type_id',payment_type_id,'payment_type_name',payment_type_name,'currency',currency,
          'expected_minor',expected_minor,'declared_minor',declared_minor,'variance_minor',variance_minor,'note',note))
          FROM cashier_shift_closing_counts WHERE shift_id=s.id),NULL
      FROM cashier_shifts s WHERE s.business_id=?1 AND s.closed_at IS NOT NULL
    ), adjustments AS MATERIALIZED (
      SELECT r.id||':close','close_shift',r.previous_closed_at,r.previous_closed_by,s.branch_id,s.profile_id,s.id,
        NULL,NULL,NULL,NULL,r.previous_counts_json,NULL
      FROM cashier_shift_reopens r JOIN cashier_shifts s ON s.id=r.shift_id WHERE s.business_id=?1
      UNION ALL SELECT r.id,'reopen_shift',r.reopened_at,r.reopened_by,s.branch_id,s.profile_id,s.id,r.reason,NULL,NULL,NULL,NULL,NULL
      FROM cashier_shift_reopens r JOIN cashier_shifts s ON s.id=r.shift_id WHERE s.business_id=?1
      UNION ALL SELECT f.id,f.kind,f.created_at,f.created_by,s.branch_id,s.profile_id,s.id,f.reason,f.reason_code,f.currency,f.amount_minor,NULL,NULL
      FROM cash_floats f JOIN cashier_shifts s ON s.id=f.shift_id WHERE s.business_id=?1
      UNION ALL SELECT r.command_id||':approve','recover_sync',r.approved_at,r.approved_by,r.branch_id,r.profile_id,
        r.command_id,r.reason,NULL,NULL,NULL,NULL,r.operator_id
      FROM pos_store_recoveries r WHERE r.business_id=?1
    ), audit AS (
      SELECT * FROM lifecycle UNION ALL SELECT * FROM adjustments
    )
    SELECT a.*,u.display_name AS actor_name,o.display_name AS original_actor_name,
      b.name AS branch_name,p.name AS profile_name,business.timezone
    FROM audit a LEFT JOIN users u ON u.id=a.actor_id LEFT JOIN users o ON o.id=a.original_actor_id
    JOIN branches b ON b.id=a.branch_id LEFT JOIN pos_profiles p ON p.id=a.profile_id
    JOIN businesses business ON business.id=b.business_id
    ORDER BY a.occurred_at DESC,a.id DESC`, [businessId]));
}
