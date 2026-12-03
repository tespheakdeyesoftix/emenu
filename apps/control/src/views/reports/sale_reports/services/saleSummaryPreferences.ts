import {
  saleSummaryChartMetrics,
  type SaleSummaryChartMetric,
  type SaleSummaryChartType,
} from "../../../../../../../shared/saleSummaryChart";
import {
  saleReportColumns,
  saleReportDefinitions,
  topSaleLimits,
  topSaleViews,
  voidSaleViews,
  type SaleReportKind,
  type SaleReportView,
} from "../../../../../../../shared/saleReports";

export type SaleReportSelection = {
  groupBy: string;
  view: SaleReportView;
  topLimit: number;
};

export function defaultSaleReportSelection(
  kind: SaleReportKind,
): SaleReportSelection {
  return {
    groupBy: saleReportDefinitions[kind].group,
    view: kind === "void-sale" ? "voids" : "top",
    topLimit: 10,
  };
}

export function normalizeSaleReportSelection(
  value: unknown,
  kind: SaleReportKind,
): SaleReportSelection {
  const defaults = defaultSaleReportSelection(kind);
  if (!value || typeof value !== "object" || Array.isArray(value))
    return defaults;
  const saved = value as Record<string, unknown>;
  const views: readonly string[] =
    kind === "top-sale"
      ? topSaleViews
      : kind === "void-sale"
        ? voidSaleViews
        : [];
  const view =
    typeof saved.view === "string" && views.includes(saved.view)
      ? (saved.view as SaleReportView)
      : defaults.view;
  const groups: readonly string[] = saleReportDefinitions[kind].groups;
  const groupBy =
    kind === "top-sale" && view === "no_sales"
      ? "product"
      : typeof saved.groupBy === "string" && groups.includes(saved.groupBy)
        ? saved.groupBy
        : defaults.groupBy;
  const limit =
    typeof saved.topLimit === "number" || typeof saved.topLimit === "string"
      ? Number(saved.topLimit)
      : NaN;
  return {
    groupBy,
    view,
    topLimit:
      kind === "top-sale" &&
      (topSaleLimits as readonly number[]).includes(limit)
        ? limit
        : defaults.topLimit,
  };
}

export type SaleSummaryPreferences = {
  showKpis: boolean;
  showChart: boolean;
  chartType: SaleSummaryChartType;
  chartShowValues: boolean;
  chartMetrics: SaleSummaryChartMetric[];
  visibleColumns: string[];
  columnsVersion: number;
};

export function defaultSaleSummaryPreferences(
  kind: SaleReportKind = "sale-summary",
  group = "",
  view = "",
): SaleSummaryPreferences {
  return {
    showKpis: true,
    showChart: true,
    chartType: "line",
    chartShowValues: false,
    chartMetrics:
      kind === "void-sale" && view === "operations"
        ? ["total_minor"]
        : ["net_minor"],
    visibleColumns: saleReportColumns(kind, group, view).map(
      (column) => column.key,
    ),
    columnsVersion: 2,
  };
}

export function normalizeSaleSummaryPreferences(
  value: unknown,
  kind: SaleReportKind = "sale-summary",
  group = "",
  view = "",
): SaleSummaryPreferences {
  const defaults = defaultSaleSummaryPreferences(kind, group, view);
  if (!value || typeof value !== "object" || Array.isArray(value))
    return defaults;
  const saved = value as Record<string, unknown>;
  const metrics = Array.isArray(saved.chartMetrics)
    ? saleSummaryChartMetrics.filter((key) =>
        (saved.chartMetrics as unknown[]).includes(key),
      )
    : defaults.chartMetrics;
  const columns = Array.isArray(saved.visibleColumns)
    ? defaults.visibleColumns.filter((key) =>
        (saved.visibleColumns as unknown[]).includes(key),
      )
    : defaults.visibleColumns;
  if (kind === "top-sale" && saved.columnsVersion !== 2 && columns.length)
    for (const key of ["contribution", "cumulative_contribution"])
      if (!columns.includes(key)) columns.push(key);
  return {
    columnsVersion: 2,
    showKpis:
      typeof saved.showKpis === "boolean" ? saved.showKpis : defaults.showKpis,
    showChart:
      typeof saved.showChart === "boolean"
        ? saved.showChart
        : defaults.showChart,
    chartType:
      (["line", "bar", "area"] as const).find(
        (type) => type === saved.chartType,
      ) || defaults.chartType,
    chartShowValues:
      typeof saved.chartShowValues === "boolean"
        ? saved.chartShowValues
        : defaults.chartShowValues,
    chartMetrics:
      Array.isArray(saved.chartMetrics) &&
      saved.chartMetrics.length &&
      !metrics.length
        ? defaults.chartMetrics
        : metrics,
    visibleColumns: columns.length ? columns : defaults.visibleColumns,
  };
}
