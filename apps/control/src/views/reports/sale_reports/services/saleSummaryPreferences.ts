import {
  saleSummaryChartMetrics,
  type SaleSummaryChartMetric,
  type SaleSummaryChartType,
} from "../../../../../../../shared/saleSummaryChart";
import {
  saleReportColumns,
  type SaleReportKind,
} from "../../../../../../../shared/saleReports";

export type SaleSummaryPreferences = {
  showKpis: boolean;
  showChart: boolean;
  chartType: SaleSummaryChartType;
  chartShowValues: boolean;
  chartMetrics: SaleSummaryChartMetric[];
  visibleColumns: string[];
};

export function defaultSaleSummaryPreferences(
  kind: SaleReportKind = "sale-summary",
): SaleSummaryPreferences {
  return {
    showKpis: true,
    showChart: true,
    chartType: "line",
    chartShowValues: false,
    chartMetrics: ["net_minor"],
    visibleColumns: saleReportColumns(kind).map((column) => column.key),
  };
}

export function normalizeSaleSummaryPreferences(
  value: unknown,
  kind: SaleReportKind = "sale-summary",
): SaleSummaryPreferences {
  const defaults = defaultSaleSummaryPreferences(kind);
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
  return {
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
