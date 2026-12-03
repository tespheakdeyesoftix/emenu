import {
  defaultPivotLayout,
  defaultPivotSort,
  pivotMeasures,
  validatePivotLayout,
  type PivotLayout,
  type PivotMeasure,
  type PivotSort,
} from "../../../../../../../shared/saleAnalytics";
export type AnalyticsPreferences = {
  layout: PivotLayout;
  sort: PivotSort;
  showKpis: boolean;
  showChart: boolean;
  chartType: "line" | "bar" | "area";
  chartShowValues: boolean;
  chartAxis: "auto" | "rows" | "columns";
  chartMeasure: PivotMeasure;
  chartSeries: string[];
  columnPageSize: number;
};
export const defaultAnalyticsPreferences = (
  mobile = false,
): AnalyticsPreferences => ({
  layout: defaultPivotLayout(),
  sort: defaultPivotSort(["category"]),
  showKpis: true,
  showChart: true,
  chartType: "bar",
  chartShowValues: false,
  chartAxis: "auto",
  chartMeasure: "total_minor",
  chartSeries: [],
  columnPageSize: mobile ? 3 : 6,
});
export function normalizeAnalyticsPreferences(
  value: unknown,
  mobile = false,
): AnalyticsPreferences {
  const defaults = defaultAnalyticsPreferences(mobile);
  if (!value || typeof value !== "object" || Array.isArray(value))
    return defaults;
  const raw = value as Partial<AnalyticsPreferences>;
  let layout = defaults.layout;
  try {
    layout = validatePivotLayout(raw.layout);
  } catch {}
  const sort = { ...defaultPivotSort(layout.rows), ...raw.sort };
  if (
    !["label", "total", "cell"].includes(sort.target) ||
    !pivotMeasures.includes(sort.measure) ||
    !["asc", "desc"].includes(sort.direction) ||
    typeof sort.columnKey !== "string"
  )
    Object.assign(sort, defaultPivotSort(layout.rows));
  if (!layout.measures.includes(sort.measure))
    sort.measure = layout.measures[0];
  return {
    layout,
    sort,
    showKpis: typeof raw.showKpis === "boolean" ? raw.showKpis : true,
    showChart: typeof raw.showChart === "boolean" ? raw.showChart : true,
    chartType: ["line", "bar", "area"].includes(raw.chartType || "")
      ? raw.chartType!
      : "bar",
    chartShowValues: raw.chartShowValues === true,
    chartAxis: ["auto", "rows", "columns"].includes(raw.chartAxis || "")
      ? raw.chartAxis!
      : "auto",
    chartMeasure: layout.measures.includes(raw.chartMeasure!)
      ? raw.chartMeasure!
      : layout.measures[0],
    chartSeries: Array.isArray(raw.chartSeries)
      ? raw.chartSeries
          .filter((v) => typeof v === "string" && v.length < 1024)
          .slice(0, 5)
      : [],
    columnPageSize: [3, 6, 12].includes(Number(raw.columnPageSize))
      ? Number(raw.columnPageSize)
      : defaults.columnPageSize,
  };
}
