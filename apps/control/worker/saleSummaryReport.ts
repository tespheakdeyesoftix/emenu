import {
  emptySaleSummaryChartDay,
  SALE_SUMMARY_MAX_DAYS,
  saleSummaryGroups,
  type SaleSummaryFilters,
  type SaleSummaryOptions,
} from "../../../shared/saleSummaryReport";
import {
  choice,
  conflict,
  invalid,
  missing,
  recordId,
  respond,
  sql,
} from "./posApiCore";
import { dashboardDate } from "./posDashboard";
import { readBusinessSaleFilterOptions } from "./posApiSales";
import { businessRevenueGroups } from "./posRevenueGroups";
import { saleTypeNameSql } from "./posSaleTypes";
import {
  createSaleReportAccumulator,
  sortSaleReportRows,
  type ReportSale,
  type ReportLine,
  type ReportPayment,
} from "./saleReports";
import {
  saleReportDefinitions,
  saleReportColumns,
  topSaleGroups,
  topSaleLimits,
  type SaleReportKind,
  type SaleReport,
} from "../../../shared/saleReports";

export async function readSaleSummaryOptions(
  db: D1Database,
  businessId: string,
) {
  const [
    response,
    groups,
    revenue,
    historicalRevenue,
    workingDays,
    cashierShifts,
  ] = await Promise.all([
    readBusinessSaleFilterOptions(db, businessId),
    sql(
      db,
      "SELECT id,name,branch_id FROM table_groups WHERE business_id=? ORDER BY name,id",
      businessId,
    ).all(),
    businessRevenueGroups(db, businessId),
    sql(
      db,
      `SELECT DISTINCT l.revenue_group AS id FROM sale_products l JOIN sales s ON s.id=l.sale_id
      WHERE s.business_id=? AND l.revenue_group IS NOT NULL AND l.revenue_group<>''`,
      businessId,
    ).all<{ id: string }>(),
    sql(
      db,
      `SELECT d.id,d.branch_id,
      d.business_date || ' · ' || COALESCE(NULLIF(d.document_number,''),d.id) || ' · ' || b.name AS name
      FROM working_days d JOIN branches b ON b.id=d.branch_id AND b.business_id=d.business_id
      WHERE d.business_id=? ORDER BY d.business_date DESC,d.opened_at DESC,d.id`,
      businessId,
    ).all(),
    sql(
      db,
      `SELECT s.id,s.branch_id,s.profile_id,s.working_day_id,
      COALESCE(d.business_date,s.business_date,substr(s.opened_at,1,10)) || ' · ' ||
      COALESCE(NULLIF(s.document_number,''),s.id) || ' · ' || p.name || ' · ' || COALESCE(u.display_name,s.opened_by) AS name
      FROM cashier_shifts s JOIN pos_profiles p ON p.id=s.profile_id AND p.business_id=s.business_id
      LEFT JOIN working_days d ON d.id=s.working_day_id AND d.business_id=s.business_id
      LEFT JOIN users u ON u.id=s.opened_by
      WHERE s.business_id=? ORDER BY s.opened_at DESC,s.id`,
      businessId,
    ).all(),
  ]);
  const options = (await response.json()) as Omit<
    SaleSummaryOptions,
    "table_groups" | "revenue_groups" | "working_days" | "cashier_shifts"
  >;
  const revenueGroups = new Map(
    revenue.groups.map((group) => [
      group.id,
      { id: group.id, name: group.name },
    ]),
  );
  for (const group of historicalRevenue.results)
    if (!revenueGroups.has(group.id))
      revenueGroups.set(group.id, { id: group.id, name: group.id });
  return respond({
    ...options,
    table_groups: groups.results,
    working_days: workingDays.results,
    cashier_shifts: cashierShifts.results,
    revenue_groups: [...revenueGroups.values()].sort((a, b) =>
      a.name.localeCompare(b.name),
    ),
  });
}

export async function readSaleSummary(
  db: D1Database,
  url: URL,
  businessId: string,
  kind: SaleReportKind = "sale-summary",
) {
  const p = url.searchParams;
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
  const group =
    kind === "sale-summary"
      ? choice(p.get("group_by") || "category", "group_by", saleSummaryGroups)
      : kind === "top-sale"
        ? choice(p.get("group_by") || "product", "group_by", topSaleGroups)
        : "date";
  const topLimit =
    kind === "top-sale" ? Number(p.get("top_limit") || 10) : undefined;
  if (
    topLimit !== undefined &&
    !(topSaleLimits as readonly number[]).includes(topLimit)
  )
    invalid("Choose a Top Sale limit of 10, 20, 50 or 100");
  const columns = saleReportColumns(kind);
  const sortBy = choice(
    p.get("sort_by") || saleReportDefinitions[kind].sort,
    "sort_by",
    columns.map((column) => column.key),
  );
  const sortDir = choice(
    p.get("sort_dir") || (kind === "hourly-sale-summary" ? "asc" : "desc"),
    "sort_dir",
    ["asc", "desc"] as const,
  );
  const page = Number(p.get("page") || 1),
    pageSize = Number(p.get("page_size") || 25);
  const fullOutput =
    choice(p.get("output") || "paged", "output", [
      "paged",
      "print",
      "export",
    ] as const) !== "paged";
  if (
    !Number.isSafeInteger(page) ||
    page < 1 ||
    ![10, 25, 50, 100].includes(pageSize)
  )
    invalid("Invalid report pagination");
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
  if (filters.reversals !== "include")
    where.push(
      `s.reverses_sale_id IS ${filters.reversals === "only" ? "NOT " : ""}NULL`,
    );
  const joins = `FROM sales s LEFT JOIN pos_profiles pp ON pp.id=s.profile_id AND pp.business_id=s.business_id
    JOIN branches b ON b.id=s.branch_id AND b.business_id=s.business_id
    LEFT JOIN restaurant_tables rt ON rt.id=s.table_id AND rt.business_id=s.business_id
    LEFT JOIN table_groups tg ON tg.id=rt.group_id AND tg.business_id=s.business_id`;
  const clause = where.join(" AND ");
  const fingerprint = () =>
    sql(
      db,
      `SELECT COUNT(*) AS count,COALESCE(SUM(s.revision),0) AS revision,
    COALESCE(SUM(s.rowid),0) AS identities,MAX(s.updated_at) AS updated ${joins} WHERE ${clause}`,
      ...values,
    ).first<{ count: number }>();
  const before = await fingerprint();
  if ((before?.count || 0) > 50_000)
    invalid(
      "This report exceeds 50,000 sale records. Narrow the dates, branch or POS profile.",
    );
  const revenue = await businessRevenueGroups(db, businessId);
  const accumulator = createSaleReportAccumulator(
    kind,
    group,
    business.currency,
    timezone,
    revenue.groups,
    filters.revenue_group,
    filters.payment_type_id,
  );
  let cursorDate = "",
    cursorId = "",
    scanned = 0;
  while (true) {
    const sales = (
      await sql(
        db,
        `SELECT s.id,s.business_date,s.currency,s.secondary_exchange_rate,s.subtotal_minor,s.discount_minor,
      s.guest_cover,s.tax_minor,s.total_minor,s.tax_mode,s.tax_rate_bps,s.tax_rule_json,
      s.document_number,s.status,s.settled_at,s.reason,s.customer_name,b.name AS branch_name,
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
    try {
      for (const sale of sales)
        accumulator.accept(
          sale,
          bySale.get(sale.id) || [],
          payments.get(sale.id) || [],
        );
    } catch (error) {
      invalid(
        error instanceof Error ? error.message : "Cannot calculate report",
      );
    }
    const last = sales[sales.length - 1];
    cursorDate = last.business_date;
    cursorId = last.id;
    if (sales.length < 500) break;
  }
  if (JSON.stringify(before) !== JSON.stringify(await fingerprint()))
    conflict(
      "REPORT_CHANGED",
      "Sales changed while the report was loading. Run the report again.",
    );
  const result = accumulator.finish();
  const sortedRows = sortSaleReportRows(
    result.rows.map((row) => ({ ...row })),
    sortBy,
    sortDir,
  );
  const rows =
    kind === "top-sale"
      ? sortedRows.filter((row) => row.id !== "__adjustment").slice(0, topLimit)
      : sortedRows;
  if (fullOutput && rows.length > 10_000)
    invalid(
      "Printing and exporting are limited to 10,000 rows. Narrow the report filters.",
    );
  const outputPageSize = fullOutput ? Math.max(1, rows.length) : pageSize;
  const pages = Math.max(1, Math.ceil(rows.length / outputPageSize)),
    currentPage = fullOutput ? 1 : Math.min(page, pages);
  const chartRows =
    kind === "hourly-sale-summary"
      ? [...rows].sort((a, b) => a.label.localeCompare(b.label))
      : kind === "top-sale"
        ? rows
        : kind === "payment-type-breakdown"
          ? rows
          : undefined;
  const report: SaleReport = {
    meta: {
      currency: business.currency,
      timezone,
      generated_at: new Date().toISOString(),
      filters,
      group_by: accumulator.group,
      report_kind: kind,
      ...(topLimit !== undefined ? { top_limit: topLimit } : {}),
    },
    columns,
    chart_rows: chartRows?.map((row) => ({
      ...row,
      period: row.label,
      value: row.net_minor,
    })),
    chart_interval:
      kind === "hourly-sale-summary"
        ? "hour"
        : kind === "top-sale"
          ? (group as (typeof topSaleGroups)[number])
          : kind === "payment-type-breakdown"
            ? "payment_type"
            : undefined,
    summary: result.summary,
    chart: Array.from({ length: days }, (_, index) => {
      const date = new Date(Date.parse(from) + index * 86400000)
        .toISOString()
        .slice(0, 10);
      return result.days.get(date) || emptySaleSummaryChartDay(date);
    }),
    rows: rows.slice(
      (currentPage - 1) * outputPageSize,
      currentPage * outputPageSize,
    ),
    pagination: {
      page: currentPage,
      page_size: outputPageSize,
      total: rows.length,
      pages,
    },
    sort: { by: sortBy, direction: sortDir },
  };
  return respond(report);
}
