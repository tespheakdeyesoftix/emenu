import { addBookingDays } from "../../../../../shared/booking";
import type { PayrollRun } from "../../../../../shared/employeePayroll";
import { formatBusinessDate } from "../../utils/salesTable";

export const payrollPeriod = (
  run: Pick<PayrollRun, "periodStart" | "periodEnd">,
) =>
  `${formatBusinessDate(run.periodStart)} – ${formatBusinessDate(addBookingDays(run.periodEnd, -1))}`;

export const payrollStatusLabels = {
  draft: "payroll.draft",
  pending: "payroll.pendingApproval",
  changesRequested: "payroll.changesRequested",
  approved: "payroll.approved",
  finalized: "payroll.finalized",
  cancelled: "payroll.cancelled",
} satisfies Record<PayrollRun["status"], string>;

export function payrollStatusTheme(run: PayrollRun) {
  if (run.cancelledAt) return "gray";
  if (run.status === "changesRequested") return "amber";
  return run.finalizedAt || run.approvedAt ? "green" : "blue";
}
