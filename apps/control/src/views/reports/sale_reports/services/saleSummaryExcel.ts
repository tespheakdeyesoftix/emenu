import type {
  SaleReport,
  SaleReportRow,
} from "../../../../../../../shared/saleReports";
import {
  createTableExport,
  type ExportCell,
} from "../../../../utils/tableExport";
import {
  reportColumnLabel,
  reportCell,
  reportTotalLabel,
} from "./saleReportPresentation";

export function saleSummaryExcelData(
  report: SaleReport,
  t: (key: string) => string,
) {
  if (report.rows.length !== report.pagination.total)
    throw Error(t("saleSummary.print.incomplete"));
  const kind = report.meta.report_kind || "sale-summary";
  const headers = report.columns.map(
    (column) =>
      reportColumnLabel(t, kind, report.meta.group_by, column.key) +
      (column.format === "money"
        ? ` (${column.currency_key ? t("saleReports.originalCurrency") : report.meta.currency})`
        : ""),
  );
  const values = (
    row: SaleReportRow | SaleReport["summary"],
    total = false,
  ): ExportCell[] =>
    report.columns.map((column) => {
      if (total && column.key === "label") return reportTotalLabel(t, kind);
      const value = (row as Record<string, unknown>)[column.key];
      if (typeof value === "number") {
        const currency = column.currency_key
          ? (row as SaleReportRow)[column.currency_key]
          : report.meta.currency;
        return column.format === "money" && currency === "USD"
          ? value / 100
          : value;
      }
      return reportCell(report, row, column.key, t, String, String);
    });
  return {
    headers,
    rows: [
      ...report.rows.map((row) => values(row)),
      values(report.summary, true),
    ],
  };
}
export function saleSummaryExcel(
  report: SaleReport,
  t: (key: string) => string,
) {
  const data = saleSummaryExcelData(report, t);
  return createTableExport(
    "xlsx",
    data.headers,
    data.rows,
    report.columns.flatMap((column, index) =>
      column.format === "percent" ? [index] : [],
    ),
  );
}
