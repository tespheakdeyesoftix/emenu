import {
  createTableExport,
  type ExportCell,
  type TableExportFormat,
} from "../../utils/tableExport";
import { saleSummaryPrintHtml } from "../reports/sale_reports/services/saleSummaryPrintHtml";

export type BookingReportOutput = {
  title: string;
  group: string;
  period: string;
  branch: string;
  columns: { key: string; label: string; numeric: boolean }[];
  rows: Record<string, ExportCell>[];
  totals: Record<string, ExportCell>;
  kpis: { label: string; value: string }[];
  locale: string;
  business: string;
  printed: string;
  empty: string;
};
export function bookingReportExport(
  format: TableExportFormat,
  data: BookingReportOutput,
) {
  return createTableExport(
    format,
    data.columns.map(({ label }) => label),
    data.rows.map((row) => data.columns.map(({ key }) => row[key] ?? "")),
  );
}
export function bookingReportPrintHtml(data: BookingReportOutput) {
  const keys = data.columns.map(({ key }) => key);
  const cells = (row: Record<string, ExportCell>) =>
    Object.fromEntries(keys.map((key) => [key, String(row[key] ?? "")]));
  return saleSummaryPrintHtml(
    {
      title: data.title,
      locale: data.locale,
      period: data.period,
      group: data.group,
      filters: [
        { label: data.locale === "km" ? "សាខា" : "Branch", value: data.branch },
      ],
      kpis: data.kpis,
      chartTitle: "",
      columns: data.columns,
      rows: data.rows.map(cells),
      totals: cells(data.totals),
      empty: data.empty,
      footer: {
        businessCode: {
          label: data.locale === "km" ? "អាជីវកម្ម" : "Business",
          value: data.business,
        },
        pageLabel: data.locale === "km" ? "ទំព័រ" : "Page",
        printed: data.printed,
      },
    },
    {
      header: true,
      filters: true,
      kpis: true,
      chart: false,
      footer: true,
      columns: keys,
    },
  );
}
