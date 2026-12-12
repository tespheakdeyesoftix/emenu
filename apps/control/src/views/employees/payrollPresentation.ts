import { addBookingDays } from "../../../../../shared/booking";
import type {
  PayrollLine,
  PayrollPrintData,
  PayrollRun,
} from "../../../../../shared/employeePayroll";
import { formatBusinessDate } from "../../utils/salesTable";

const payrollRunIdPattern =
  /^(?:[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}|payrun_[0-9a-f]{20})([0-9a-f]{12})$/i;

export function payrollCommissionSaleDescription(
  line: Pick<PayrollLine, "serviceName" | "portionName" | "durationMin">,
  duration: (minutes: number) => string,
) {
  const portion = line.portionName?.trim();
  return [
    line.serviceName?.trim(),
    portion && portion.toLowerCase() !== "normal" ? portion : null,
    Number.isSafeInteger(line.durationMin) && (line.durationMin ?? 0) > 0
      ? duration(line.durationMin!)
      : null,
  ]
    .filter(Boolean)
    .join(" · ");
}

export function payrollRunReference(id: string) {
  return id.match(payrollRunIdPattern)?.[1] ?? id;
}

export const payrollRegisterSignatureKeys = [
  "preparedBy",
  "reviewedBy",
  "approvedBy",
] as const;

export function payrollPrintComponents(data: PayrollPrintData) {
  const used = new Set(
    data.payslips.flatMap(({ componentAmounts }) =>
      Object.keys(componentAmounts),
    ),
  );
  return data.components.filter(({ code }) => used.has(code));
}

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
