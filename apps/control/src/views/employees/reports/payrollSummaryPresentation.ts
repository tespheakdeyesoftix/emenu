import {
  payrollSummaryMetrics,
  type PayrollSummaryGroup,
  type PayrollSummaryMetric,
  type PayrollSummaryResult,
  type PayrollSummaryRow,
} from "../../../../../../shared/payrollSummaryReport";
import type { SaleReportColumn } from "../../../../../../shared/saleReports";
import type { PayrollComponent } from "../../../../../../shared/employeePayroll";
import { formatPosAmount } from "../../../utils/currency";
import { formatBusinessDate } from "../../../utils/salesTable";

export const payrollSummaryColumns: SaleReportColumn[] = [
  { key: "label", format: "text", sortable: true },
  ...payrollSummaryMetrics.map((key): SaleReportColumn => ({
    key,
    format: key.endsWith("_minor") ? "money" : "number",
    sortable: true,
  })),
];

export const payrollSummaryAttendanceColumns: SaleReportColumn[] = [
  "present",
  "absent",
].map((key) => ({
  key: `attendance.${key}`,
  format: "number",
  sortable: false,
}));

const componentPrefix = "component:";
export const isPayrollSummaryAttendanceColumn = (key: string) =>
  key.startsWith("attendance.");
export const isPayrollSummaryComponentColumn = (key: string) =>
  key.startsWith(componentPrefix);

export function payrollSummaryIncludesColumns(
  result: PayrollSummaryResult,
  columns: string[],
) {
  return (
    (!columns.some(isPayrollSummaryAttendanceColumn) ||
      result.totals.every(({ attendance }) => attendance !== undefined)) &&
    (!columns.some(isPayrollSummaryComponentColumn) ||
      result.totals.every(
        ({ componentAmounts }) => componentAmounts !== undefined,
      ))
  );
}

export function payrollSummaryComponentColumns(
  components: PayrollComponent[],
): SaleReportColumn[] {
  return components.map(({ code }) => ({
    key: componentPrefix + code,
    format: "money",
    sortable: false,
  }));
}

export const payrollSummaryGroupLabels = {
  period: "payrollSummary.periodStart",
  branch: "saleSummary.branch_id",
  employee: "payrollSummary.employee",
} satisfies Record<PayrollSummaryGroup, string>;

export const payrollSummaryMetricLabels = {
  employees: "payroll.employees",
  payslips: "payroll.payslips",
  gross_minor: "payroll.gross",
  deductions_minor: "payroll.deductions",
  net_minor: "payroll.net",
  paid_minor: "payrollSummary.paid",
  outstanding_minor: "payrollSummary.outstanding",
} satisfies Record<PayrollSummaryMetric, string>;

export const payrollSummaryColors = {
  employees: "#2563eb",
  payslips: "#0891b2",
  gross_minor: "#7c3aed",
  deductions_minor: "#e11d48",
  net_minor: "#0f766e",
  paid_minor: "#65a30d",
  outstanding_minor: "#d97706",
} satisfies Record<PayrollSummaryMetric, string>;

export function payrollSummaryCell(
  row: PayrollSummaryRow,
  key: string,
  group: PayrollSummaryGroup,
  number: (value: number) => string,
) {
  if (key === "label")
    return group === "period" ? formatBusinessDate(row.label) : row.label;
  const value = payrollSummaryColumnValue(row, key);
  if (value === undefined) return "";
  return key.endsWith("_minor") || isPayrollSummaryComponentColumn(key)
    ? formatPosAmount(value, row.currency)
    : number(value);
}

export function payrollSummaryColumnValue(row: PayrollSummaryRow, key: string) {
  if (isPayrollSummaryComponentColumn(key)) {
    return (
      row.componentAmounts &&
      (row.componentAmounts[key.slice(componentPrefix.length)] ?? 0)
    );
  }
  if (isPayrollSummaryAttendanceColumn(key)) {
    return row.attendance?.[
      key === "attendance.present" ? "present" : "absent"
    ];
  }
  return row[key as PayrollSummaryMetric];
}

export function payrollSummaryTotals(
  result: PayrollSummaryResult,
  label: string,
): PayrollSummaryRow[] {
  return result.totals.map((row) => ({
    ...row,
    id: `total-${row.currency}`,
    label,
  }));
}

export function payrollSummaryChartCurrency(
  result: PayrollSummaryResult | undefined,
  businessCurrency: PayrollSummaryRow["currency"],
) {
  const totals = result?.totals ?? [];
  return totals.length === 1 ? totals[0].currency : businessCurrency;
}

export function payrollSummaryChartRows(
  result: PayrollSummaryResult,
  currency: PayrollSummaryRow["currency"],
) {
  const periods = new Map(
    result.chart
      .filter((row) => row.currency === currency)
      .map((row) => [row.period, row]),
  );
  const date = new Date(result.filters.from);
  date.setUTCDate(1);
  const end = Date.parse(result.filters.to);
  const empty = Object.fromEntries(
    payrollSummaryMetrics.map((key) => [key, 0]),
  );
  const rows = [];
  while (date.getTime() <= end) {
    const iso = date.toISOString().slice(0, 10);
    const period = formatBusinessDate(iso);
    rows.push({ ...empty, ...periods.get(iso), label: period, period });
    date.setUTCMonth(date.getUTCMonth() + 1);
  }
  return rows;
}
