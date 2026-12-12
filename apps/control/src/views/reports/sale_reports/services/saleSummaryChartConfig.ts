import type { AxisChartProps } from "frappe-ui/charts";
import type { SaleSummaryChartMetric } from "../../../../../../../shared/saleSummaryChart";

export const saleSummaryChartColors: Record<SaleSummaryChartMetric, string> = {
  net_minor: "#0f766e",
  total_minor: "#2563eb",
  gross_minor: "#7c3aed",
  discount_minor: "#e11d48",
  tax_minor: "#d97706",
  bills: "#0891b2",
  quantity: "#65a30d",
  guest_cover: "#c026d3",
};
export function saleSummaryChartConfig(
  keys: readonly SaleSummaryChartMetric[],
  label: (key: SaleSummaryChartMetric) => string,
  money: (value: number) => string,
  number: (value: number) => string,
  axisLabels: { money: string; number: string },
) {
  return reportChartConfig(keys, label, saleSummaryChartColors, money, number, axisLabels);
}

export function reportChartConfig<Metric extends string>(
  keys: readonly Metric[],
  label: (key: Metric) => string,
  colors: Record<Metric, string>,
  money: (value: number) => string,
  number: (value: number) => string,
  axisLabels: { money: string; number: string },
) {
  const amounts = keys.filter((key) => key.endsWith("_minor"));
  const counts = keys.filter((key) => !key.endsWith("_minor"));
  return {
    y: amounts.length ? amounts : counts,
    y2: amounts.length && counts.length ? counts : undefined,
    yAxis: {
      format: amounts.length ? money : number,
      title: amounts.length ? axisLabels.money : axisLabels.number,
    },
    y2Axis: { format: number, title: axisLabels.number },
    seriesConfig: Object.fromEntries(
      keys.map((key) => [
        key,
        {
          label: label(key),
          color: colors[key],
          format: key.endsWith("_minor") ? money : number,
        },
      ]),
    ) as AxisChartProps["seriesConfig"],
  };
}
export type SaleSummaryChartConfig = ReturnType<typeof saleSummaryChartConfig>;
