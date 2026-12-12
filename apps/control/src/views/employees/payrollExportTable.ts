import type { PayrollAttendanceCounts } from "../../../../../shared/employeeAttendance";
import type {
  PayrollComponent,
  PayrollRunDetail,
} from "../../../../../shared/employeePayroll";
import type { ExportCell } from "../../utils/tableExport";
import { formatBusinessDate } from "../../utils/salesTable";
import { payrollPeriod } from "./payrollPresentation";

export function payrollExportTable(
  payroll: PayrollRunDetail,
  attendance: PayrollAttendanceCounts | undefined,
  t: (key: string) => string,
  componentLabel: (component: PayrollComponent) => string,
) {
  const headers = [
    "employee.code",
    "employee.name",
    "employee.branch",
    "payroll.exportPeriod",
    "sales.columns.currency",
    "employee.status",
    "payroll.paymentDate",
    "attendance.present",
    "attendance.absent",
  ]
    .map(t)
    .concat(payroll.components.map(componentLabel), [
      t("payroll.gross"),
      t("payroll.deductions"),
      t("payroll.net"),
    ]);
  const money = (amount: number, currency: string) =>
    amount / (currency === "USD" ? 100 : 1);
  const rows: ExportCell[][] = payroll.payslips.map((p) => [
    p.employeeCode,
    p.employeeName,
    p.branchName,
    payrollPeriod(payroll.run),
    p.currency,
    t(
      p.paidOn
        ? "payroll.paid"
        : p.netMinor > 0
          ? "payroll.unpaid"
          : "payroll.noPaymentDue",
    ),
    p.paidOn ? formatBusinessDate(p.paidOn) : "",
    attendance?.[p.id]?.present ?? "",
    attendance?.[p.id]?.absent ?? "",
    ...payroll.components.map((c) =>
      money(p.componentAmounts[c.code] ?? 0, p.currency),
    ),
    money(p.grossMinor, p.currency),
    money(p.deductionMinor, p.currency),
    money(p.netMinor, p.currency),
  ]);
  // Separate currencies so spreadsheet totals never combine dollars and riel.
  for (const currency of [
    ...new Set(payroll.payslips.map((p) => p.currency)),
  ]) {
    const payslips = payroll.payslips.filter((p) => p.currency === currency);
    const sum = (read: (p: (typeof payslips)[number]) => number) =>
      money(
        payslips.reduce((n, p) => n + read(p), 0),
        currency,
      );
    rows.push([
      "",
      t("payroll.totalRow"),
      "",
      payrollPeriod(payroll.run),
      currency,
      "",
      "",
      "",
      "",
      ...payroll.components.map((c) =>
        sum((p) => p.componentAmounts[c.code] ?? 0),
      ),
      sum((p) => p.grossMinor),
      sum((p) => p.deductionMinor),
      sum((p) => p.netMinor),
    ]);
  }
  return { headers, rows };
}
