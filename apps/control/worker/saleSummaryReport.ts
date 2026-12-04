import { cachedReportData } from "./saleReportCache";
import {
  readSaleReportPeriod,
  saleReportScope,
  scanSaleReport,
} from "./saleReportSource";
import {
  emptySaleSummaryChartDay,
  saleSummaryGroups,
  type SaleSummaryOptions,
} from "../../../shared/saleSummaryReport";
import {
  choice,
  conflict,
  invalid,
  respond,
  sql,
} from "./posApiCore";
import { readBusinessSaleFilterOptions } from "./posApiSales";
import { businessRevenueGroups } from "./posRevenueGroups";
import { noSaleProductRows } from "./saleReportCatalog";
import {
  createSaleReportAccumulator,
  addSaleContributions,
  sortSaleReportRows,
} from "./saleReports";
import {
  saleReportDefinitions,
  saleReportColumns,
  topSaleGroups,
  topSaleLimits,
  topSaleViews,
  voidSaleViews,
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
  const { business, timezone, from, to, days, today } = await readSaleReportPeriod(
    db,
    p,
    businessId,
  );
  const view =
    kind === "top-sale"
      ? choice(p.get("view") || "top", "view", topSaleViews)
      : kind === "void-sale"
        ? choice(p.get("view") || "voids", "view", voidSaleViews)
        : undefined;
  const group =
    kind === "sale-summary"
      ? choice(p.get("group_by") || "category", "group_by", saleSummaryGroups)
      : kind === "top-sale"
        ? choice(p.get("group_by") || "product", "group_by", topSaleGroups)
        : kind === "payment-type-breakdown"
          ? choice(p.get("group_by") || "payment_type", "group_by", [
              "payment_type",
              "currency",
            ] as const)
          : "date";
  if (view === "no_sales" && group !== "product")
    invalid("No Sales is available for products only.");
  const topLimit =
    kind === "top-sale" && view !== "no_sales"
      ? Number(p.get("top_limit") || 10)
      : undefined;
  if (
    topLimit !== undefined &&
    !(topSaleLimits as readonly number[]).includes(topLimit)
  )
    invalid("Choose a Top Sale limit of 10, 20, 50 or 100");
  const columns = saleReportColumns(kind, group, view);
  const sortBy = choice(
    p.get("sort_by") || saleReportDefinitions[kind].sort,
    "sort_by",
    columns.filter((column) => column.sortable).map((column) => column.key),
  );
  const sortDir = choice(
    p.get("sort_dir") ||
      (kind === "hourly-sale-summary" || view === "low" || view === "no_sales"
        ? "asc"
        : "desc"),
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
  const scope = saleReportScope(p, businessId, from, to, kind, group);
  const filters = scope.filters;
  const { data: result, status } = await cachedReportData(
    db, url, businessId, ["summary", kind, group, view, filters, business.currency, timezone],
    async () => {
      const {
        values,
        joins,
        clause,
        positiveSaleClause,
        positiveSaleValues,
      } = scope;
      const fingerprint = () =>
        sql(
          db,
          `SELECT COUNT(*) AS count,COALESCE(SUM(s.revision),0) AS revision,
        COALESCE(SUM(s.rowid),0) AS identities,MAX(s.updated_at) AS updated ${joins} WHERE ${view === "no_sales" ? positiveSaleClause : clause}`,
          ...(view === "no_sales" ? positiveSaleValues : values),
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
        view,
      );
      try {
        for await (const batch of scanSaleReport(db, scope, kind))
          accumulator.accept(batch.sale, batch.lines, batch.payments);
      } catch (error) {
        invalid(error instanceof Error ? error.message : "Cannot calculate report");
      }
      const catalogRows =
        view === "no_sales"
          ? await noSaleProductRows(
              db,
              businessId,
              filters,
              joins,
              positiveSaleClause,
              positiveSaleValues,
            )
          : undefined;
      if (JSON.stringify(before) !== JSON.stringify(await fingerprint()))
        conflict(
          "REPORT_CHANGED",
          "Sales changed while the report was loading. Run the report again.",
        );
      const result = accumulator.finish();
      return {
        group: accumulator.group,
        generatedAt: new Date().toISOString(),
        summary: result.summary,
        rows: catalogRows ?? result.rows,
        chart: Array.from({ length: days }, (_, index) => {
          const date = new Date(Date.parse(from) + index * 86400000)
            .toISOString()
            .slice(0, 10);
          return result.days.get(date) || emptySaleSummaryChartDay(date);
        }),
      };
    },
    result => result.rows.length <= 10_000,
    // A void can reference a merge destination outside the selected dates.
    to < today && kind !== "void-sale" ? to : undefined,
  );
  const sortedRows = sortSaleReportRows(
    result.rows.map((row) => ({ ...row })),
    sortBy === "contribution" ? "total_minor" : sortBy,
    sortDir,
  );
  const rows =
    kind === "top-sale"
      ? addSaleContributions(
          sortedRows.filter((row) => row.id !== "__adjustment"),
          result.summary.total_minor,
        ).slice(0, topLimit)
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
        ? view === "no_sales"
          ? []
          : rows
        : kind === "payment-type-breakdown"
          ? rows
          : undefined;
  const report: SaleReport = {
    meta: {
      currency: business.currency,
      timezone,
      generated_at: result.generatedAt,
      filters,
      group_by: result.group,
      report_kind: kind,
      ...(topLimit !== undefined ? { top_limit: topLimit } : {}),
      ...(view ? { view } : {}),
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
            ? (group as "payment_type" | "currency")
            : undefined,
    summary: result.summary,
    chart: result.chart,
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
  const response = respond(report);
  response.headers.set("X-Report-Cache", status);
  return response;
}
