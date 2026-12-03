import type {
  SaleReport,
  SaleReportKind,
  SaleReportRow,
} from "../../../../../../../shared/saleReports";
import {
  summarizeSaleChart,
  saleSummaryChartMetrics,
} from "../../../../../../../shared/saleSummaryChart";
import {
  formatBusinessDate,
  parseSaleTimestamp,
} from "../../../../utils/salesTable";
import {
  formatSaleSummaryChartRows,
  formatSaleSummaryGroup,
} from "./saleSummaryFormatting";

export function reportText(
  t: (key: string, params?: Record<string, string | number>) => string,
  kind: SaleReportKind,
  field: "title" | "detail" | "detailHelp" | "trend",
  meta?: Pick<SaleReport["meta"], "group_by" | "top_limit">,
) {
  if (kind === "top-sale")
    return t(`saleReports.${kind}.${field}`, {
      limit: meta?.top_limit || 10,
      group: t("saleReports.topGroups." + (meta?.group_by || "product")),
    });
  return t(
    kind === "sale-summary"
      ? `saleSummary.${field}`
      : `saleReports.${kind}.${field}`,
  );
}
export function reportColumnLabel(
  t: (key: string) => string,
  kind: SaleReportKind,
  group: string,
  key: string,
  kpi = false,
) {
  if (key === "label")
    return t(
      (kind === "top-sale"
        ? "saleReports.topViewGroups."
        : "saleSummary.groups.") + group,
    );
  if (kind === "payment-type-breakdown")
    return t("saleReports.paymentColumns." + key);
  return t(`saleSummary.${kpi ? "kpis" : "columns"}.${key}`);
}
export function reportCell(
  report: SaleReport,
  row: SaleReportRow | SaleReport["summary"],
  key: string,
  t: (key: string) => string,
  money: (n: number) => string,
  number: (n: number) => string,
) {
  const value = (row as Record<string, unknown>)[key];
  if (key === "label") {
    const detail = row as SaleReportRow;
    return detail.id === "__adjustment"
      ? t("saleSummary.adjustment")
      : formatSaleSummaryGroup(String(value || ""), report.meta.group_by) ||
          t("saleSummary.unassigned");
  }
  if (value == null) return "";
  if (key === "event_type") return t("saleReports.events." + value);
  const format = report.columns.find((column) => column.key === key)?.format;
  if (format === "date") return formatBusinessDate(String(value));
  if (format === "datetime") {
    const date = parseSaleTimestamp(String(value));
    return date
      ? new Intl.DateTimeFormat("en-GB", {
          timeZone: report.meta.timezone,
          day: "2-digit",
          month: "2-digit",
          year: "numeric",
          hour: "2-digit",
          minute: "2-digit",
          hourCycle: "h23",
        })
          .format(date)
          .replace(",", "")
      : "";
  }
  return typeof value === "number"
    ? key.endsWith("_minor")
      ? money(value)
      : number(value)
    : String(value);
}
export function reportTotalLabel(
  t: (key: string) => string,
  kind: SaleReportKind,
) {
  return t(
    kind === "top-sale"
      ? "saleReports.topAllMatching"
      : "saleSummary.allResults",
  );
}
export function reportChart(
  report: SaleReport,
  t: (key: string) => string = (key) => key,
) {
  const chart = report.chart_rows
    ? {
        rows: report.chart_rows.map((row) =>
          row.label
            ? row
            : {
                ...row,
                label: t("saleSummary.unassigned"),
                period: t("saleSummary.unassigned"),
              },
        ),
        interval: report.chart_interval || ("date" as const),
      }
    : summarizeSaleChart(
        report.chart,
        report.meta.filters.from,
        report.meta.filters.to,
        saleSummaryChartMetrics,
      );
  return {
    interval: chart.interval,
    rows: formatSaleSummaryChartRows(chart.rows, chart.interval),
  };
}
