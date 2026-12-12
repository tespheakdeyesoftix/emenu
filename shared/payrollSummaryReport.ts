import { validBookingDate } from "./booking";
import {
  payrollRunStatuses,
  type PayrollBranch,
  type PayrollComponent,
  type PayrollCurrency,
} from "./employeePayroll";

export const payrollSummaryEndpoint =
  "/api/admin/employees/reports/payroll-summary";
export const payrollSummaryOptionsEndpoint = `${payrollSummaryEndpoint}/options`;
export const PAYROLL_SUMMARY_MAX_DAYS = 3660;
export const payrollSummaryGroups = ["period", "branch", "employee"] as const;
export const payrollSummaryStatuses = payrollRunStatuses.filter(
  (status) => status !== "cancelled",
);
export const payrollSummaryMetrics = [
  "employees",
  "payslips",
  "gross_minor",
  "deductions_minor",
  "net_minor",
  "paid_minor",
  "outstanding_minor",
] as const;
export const payrollSummarySortKeys = [
  "label",
  ...payrollSummaryMetrics,
] as const;

export type PayrollSummaryGroup = (typeof payrollSummaryGroups)[number];
export type PayrollSummarySort = (typeof payrollSummarySortKeys)[number];
export type PayrollSummaryMetric = (typeof payrollSummaryMetrics)[number];
export type PayrollSummaryFigures = Record<PayrollSummaryMetric, number>;

export type PayrollSummaryFilters = {
  from: string;
  to: string;
  branchId: string;
  status: "" | (typeof payrollSummaryStatuses)[number];
  employee: string;
};
export type PayrollSummaryTotals = PayrollSummaryFigures & {
  currency: PayrollCurrency;
  attendance?: { present: number; absent: number };
  componentAmounts?: Record<string, number>;
};
export type PayrollSummaryRow = PayrollSummaryTotals & {
  id: string;
  label: string;
};
export type PayrollSummaryOptions = {
  branches: PayrollBranch[];
  components: PayrollComponent[];
};
export type PayrollSummaryResult = {
  filters: PayrollSummaryFilters;
  group: PayrollSummaryGroup;
  sort: { by: PayrollSummarySort; direction: "asc" | "desc" };
  pagination: { page: number; pages: number; total: number; page_size: number };
  rows: PayrollSummaryRow[];
  totals: PayrollSummaryTotals[];
  chart: (PayrollSummaryTotals & { period: string })[];
  generatedAt: string;
  timezone: string;
};

export function validPayrollSummaryRange(from: string, to: string) {
  const days = (Date.parse(to) - Date.parse(from)) / 86_400_000 + 1;
  return (
    validBookingDate(from) &&
    validBookingDate(to) &&
    days >= 1 &&
    days <= PAYROLL_SUMMARY_MAX_DAYS
  );
}
