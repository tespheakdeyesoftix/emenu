import {
  SALE_SUMMARY_MAX_DAYS,
  type SaleSummaryFilters,
} from "../../../shared/saleSummaryReport";
import type { SaleReportKind } from "../../../shared/saleReports";
import { choice, invalid, missing, recordId, sql } from "./posApiCore";
import { dashboardDate } from "./posDashboard";
import { saleTypeNameSql } from "./posSaleTypes";
import { deliveryCompanyNameSql } from "./posDeliveryCompanies";
import { mergedSaleTargetSql } from "./saleReportOperations";
import type { ReportSale, ReportLine, ReportPayment } from "./saleReports";

export async function readSaleReportPeriod(
  db: D1Database,
  p: URLSearchParams,
  businessId: string,
) {
  const business = await sql(
    db,
    "SELECT currency,timezone FROM businesses WHERE id=?",
    businessId,
  ).first<{ currency: "USD" | "KHR"; timezone: string }>();
  if (!business) missing("Business");
  const timezone = business.timezone || "Asia/Phnom_Penh";
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: timezone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(new Date());
  const today = ["year", "month", "day"]
    .map((key) => parts.find((part) => part.type === key)!.value)
    .join("-");
  const from = dashboardDate(p.get("from") || today.slice(0, 8) + "01"),
    to = dashboardDate(p.get("to") || today);
  const days = (Date.parse(to) - Date.parse(from)) / 86400000 + 1;
  if (days < 1 || days > SALE_SUMMARY_MAX_DAYS)
    invalid(`Choose a date range of 1 to ${SALE_SUMMARY_MAX_DAYS} days`);
  return { business, timezone, from, to, days, today };
}
export function saleReportScope(
  p: URLSearchParams,
  businessId: string,
  from: string,
  to: string,
  kind: SaleReportKind = "sale-summary",
  group: string = "date",
) {
  const filters: SaleSummaryFilters = {
    from,
    to,
    branch_id: "",
    profile_id: "",
    customer_id: "",
    table_id: "",
    table_group_id: "",
    sale_type: "",
    payment_type_id: "",
    working_day_id: "",
    shift_id: "",
    revenue_group: p.get("revenue_group") || "",
    reversals: choice(p.get("reversals") || "include", "reversals", [
      "include",
      "exclude",
      "only",
    ] as const),
  };
  const where = [
    "s.business_id=?",
    // Closing/checkout stores 'paid'; all report sections share this fixed scope.
    kind === "void-sale"
      ? "(s.status='cancelled' OR EXISTS (SELECT 1 FROM sale_products v WHERE v.sale_id=s.id AND v.status='void'))"
      : "s.status='paid'",
    "s.business_date BETWEEN ? AND ?",
  ];
  const values: unknown[] = [businessId, from, to];
  if (kind === "top-sale" && group === "table")
    where.push("s.table_id IS NOT NULL");
  if (filters.revenue_group) {
    recordId(filters.revenue_group, "revenue_group");
    where.push(
      `EXISTS (SELECT 1 FROM sale_products rg WHERE rg.sale_id=s.id ${kind === "void-sale" ? "" : "AND rg.status<>'void'"} AND rg.revenue_group=?)`,
    );
    values.push(filters.revenue_group);
  }
  for (const key of [
    "branch_id",
    "profile_id",
    "customer_id",
    "table_id",
    "sale_type",
    "table_group_id",
    "payment_type_id",
    "working_day_id",
    "shift_id",
  ] as const) {
    const value = p.get(key) || "";
    filters[key] = value;
    if (!value) continue;
    recordId(value, key);
    if (key === "payment_type_id")
      where.push(
        "EXISTS (SELECT 1 FROM active_sale_payments pay WHERE pay.sale_id=s.id AND pay.payment_type_id=? AND pay.entry_type<>'change')",
      );
    else
      where.push(`${key === "table_group_id" ? "rt.group_id" : "s." + key}=?`);
    values.push(value);
  }
  const positiveSaleClause = where.join(" AND ");
  const positiveSaleValues = [...values];
  if (filters.reversals !== "include")
    where.push(
      `s.reverses_sale_id IS ${filters.reversals === "only" ? "NOT " : ""}NULL`,
    );
  const joins = `FROM sales s LEFT JOIN pos_profiles pp ON pp.id=s.profile_id AND pp.business_id=s.business_id
    JOIN branches b ON b.id=s.branch_id AND b.business_id=s.business_id
    LEFT JOIN restaurant_tables rt ON rt.id=s.table_id AND rt.business_id=s.business_id
    LEFT JOIN table_groups tg ON tg.id=rt.group_id AND tg.business_id=s.business_id`;
  const clause = where.join(" AND ");
  return {
    filters,
    values,
    joins,
    clause,
    positiveSaleClause,
    positiveSaleValues,
  };
}
export type SaleReportScope = ReturnType<typeof saleReportScope>;
export async function* scanSaleReport(
  db: D1Database,
  scope: SaleReportScope,
  kind: SaleReportKind = "sale-summary",
) {
  const { values, joins, clause } = scope;
  let cursorDate = "",
    cursorId = "",
    scanned = 0;
  while (true) {
    const sales = (
      await sql(
        db,
        `SELECT s.id,s.branch_id,s.business_date,s.currency,s.secondary_exchange_rate,s.subtotal_minor,s.discount_minor,
      s.guest_cover,s.tax_minor,s.total_minor,s.tax_mode,s.tax_rate_bps,s.tax_rule_json,
      s.document_number,s.status,s.settled_at,s.reason,s.customer_id,s.customer_name,s.settled_by,
      s.delivery_company,${deliveryCompanyNameSql()} AS delivery_company_name,s.currency_rounding_minor,b.name AS branch_name,
      ${
        kind === "void-sale"
          ? `${mergedSaleTargetSql()} AS merged_into_bill_id,
        (SELECT COALESCE(NULLIF(target.document_number,''),target.id) FROM sales target WHERE target.id=${mergedSaleTargetSql()}) AS destination_bill,`
          : ""
      }
      COALESCE(NULLIF(json_extract(s.receipt_json,'$.closed_by_name'),''),
        (SELECT u.display_name FROM users u JOIN memberships m ON m.user_id=u.id AND m.business_id=s.business_id WHERE u.id=s.settled_by),s.settled_by) AS cashier_name,
      s.sale_type,${saleTypeNameSql()} AS sale_type_name,
      s.reverses_sale_id,s.profile_id,pp.name AS profile_name,s.table_id,COALESCE(NULLIF(s.table_label,''),NULLIF(s.table_code,''),rt.label,rt.code) AS table_name,
      tg.id AS table_group_id,tg.name AS table_group_name ${joins} WHERE ${clause} AND (s.business_date,s.id)>(?,?)
      ORDER BY s.business_date,s.id LIMIT 500`,
        ...values,
        cursorDate,
        cursorId,
      ).all<ReportSale>()
    ).results;
    if (!sales.length) break;
    scanned += sales.length;
    if (scanned > 50_000)
      invalid("The report grew beyond 50,000 records. Narrow your filters.");
    const lines = (
      await sql(
        db,
        `SELECT id,sale_id,line_number,product_id,product_name,portion_id,portion_name,category_id,category_name,revenue_group,
      quantity,unit_price_minor,tax_minor,total_minor,subtotal_minor,discount_minor,allow_discount,discount_bps,status,void_reason FROM sale_products
      WHERE sale_id IN (SELECT value FROM json_each(?)) ${kind === "void-sale" ? "" : "AND status<>'void'"} ORDER BY sale_id,line_number,id`,
        JSON.stringify(sales.map((s) => s.id)),
      ).all<ReportLine>()
    ).results;
    const bySale = new Map<string, ReportLine[]>();
    for (const line of lines) {
      const entries = bySale.get(line.sale_id) || [];
      entries.push(line);
      bySale.set(line.sale_id, entries);
    }
    const paymentRows =
      kind === "payment-type-breakdown"
        ? (
            await sql(
              db,
              "SELECT sale_id,payment_type_id,payment_type_name,currency,entry_type,amount_minor FROM active_sale_payments WHERE sale_id IN (SELECT value FROM json_each(?)) ORDER BY sale_id,line_number,id",
              JSON.stringify(sales.map((sale) => sale.id)),
            ).all<ReportPayment>()
          ).results
        : [];
    const payments = new Map<string, ReportPayment[]>();
    for (const payment of paymentRows) {
      const entries = payments.get(payment.sale_id) || [];
      entries.push(payment);
      payments.set(payment.sale_id, entries);
    }
    for (const sale of sales)
      yield {
        sale,
        lines: bySale.get(sale.id) || [],
        payments: payments.get(sale.id) || [],
      };
    const last = sales[sales.length - 1];
    cursorDate = last.business_date;
    cursorId = last.id;
    if (sales.length < 500) break;
  }
}
