import {
  salaryAdvanceComponentCode,
  type PayslipAdvanceOption,
} from "./employeeSalaryAdvance";

export const payrollEndpoint = "/api/admin/employees/payroll";
export const payrollOverviewEndpoint = `${payrollEndpoint}/overview`;
export const salaryComponentPath = "/settings/salary-components";

export const payrollCommissionCodes = [
  "STANDARD_COMMISSION",
  "OT_COMMISSION",
] as const;
export type PayrollCommissionCode = (typeof payrollCommissionCodes)[number];

export function isPayrollCommission(
  code: string,
): code is PayrollCommissionCode {
  return code === "STANDARD_COMMISSION" || code === "OT_COMMISSION";
}

export function isPayrollComponentAlwaysVisible(code: string) {
  return code === "BASIC_SALARY" || isPayrollCommission(code);
}

export function isPayrollGridAmountReadOnly(code: string) {
  return !isManualPayrollComponent(code);
}

export const payrollComponents = {
  BASIC_SALARY: { label: "Basic salary", direction: "earning" },
  STANDARD_COMMISSION: { label: "Standard commission", direction: "earning" },
  OT_COMMISSION: { label: "OT commission", direction: "earning" },
  OVERTIME_PAY: { label: "Overtime pay", direction: "earning" },
  BONUS: { label: "Bonus", direction: "earning" },
  DEDUCTION: { label: "Deduction", direction: "deduction" },
  [salaryAdvanceComponentCode]: {
    label: "Salary Deduction",
    direction: "deduction",
  },
} as const;

export type PayrollComponent = {
  code: string;
  label: string;
  direction: "earning" | "deduction";
  position: number;
  visible: boolean;
  directionEditable?: boolean;
};
export type SalaryComponentSettings = {
  components: PayrollComponent[];
  revision: number;
};

export function isManualPayrollComponent(code: string) {
  return (
    code !== "BASIC_SALARY" &&
    code !== salaryAdvanceComponentCode &&
    !isPayrollCommission(code)
  );
}

export type PayrollCurrency = "USD" | "KHR";
export type PayrollOverview = {
  periodStart: string;
  periodEnd: string;
  currencies: {
    currency: PayrollCurrency;
    basicMinor: number;
    standardMinor: number;
    otMinor: number;
    advanceMinor: number;
    trend: { month: string; netMinor: number | null }[];
  }[];
};
export type PayrollBranch = { id: string; name: string; isActive: number };
export const payrollRunStatuses = [
  "draft",
  "pending",
  "changesRequested",
  "approved",
  "finalized",
  "cancelled",
] as const;
export type PayrollRunStatus = (typeof payrollRunStatuses)[number];
export type PayrollDecision =
  | "submit"
  | "withdraw"
  | "request-changes"
  | "approve"
  | "revoke-approval"
  | "finalize"
  | "cancel";
export type PayrollRunAction =
  | PayrollDecision
  | "edit"
  | "delete"
  | "force-delete"
  | "record-payment"
  | "cancel-payment";
export type PayrollHistoryChange = {
  employeeId: string;
  employeeName: string;
  currency: PayrollCurrency;
  code: string | null;
  beforeMinor: number | null;
  afterMinor: number | null;
  beforeBranchId: string | null;
  afterBranchId: string | null;
  beforeBranchName: string | null;
  afterBranchName: string | null;
};
export type PayrollHistoryEvent = {
  action:
    | PayrollDecision
    | "generate"
    | "edit"
    | "refresh"
    | "recalculate-basic-salary"
    | "recalculate-salary-deductions"
    | "advance-repayment"
    | "cancel-payment";
  payments?: PayrollCancelledPayment[];
  actorId: string | null;
  actorName: string | null;
  at: string;
  revision: number | null;
  note: string | null;
  changes: PayrollHistoryChange[];
};
export type PayrollRun = {
  id: string;
  branchId: string | null;
  branchName: string | null;
  periodStart: string;
  periodEnd: string;
  timezone: string;
  revision: number;
  status: PayrollRunStatus;
  allowedActions?: PayrollRunAction[];
  reviewNote?: string | null;
  submittedAt: string | null;
  approvedAt: string | null;
  finalizedAt: string | null;
  cancelledAt: string | null;
};
export type PayrollRunList = {
  runs: (PayrollRun & { employees: number; pendingPayments: number })[];
  total: number;
  branches: PayrollBranch[];
  filterBranches: PayrollBranch[];
  months: string[];
};
export type PayrollRunFilters = {
  month: string;
  branchId: string;
  status: string;
};
export type PayrollApprovalRecipient = { name: string; email: string };
export type PayrollPayment = {
  amountMinor: number;
  paidOn: string;
  method: string;
  reference: string | null;
  recordedAt: string;
};
export type PayrollPaymentInput = {
  paidOn: string;
  method: string;
  reference: string;
};
export type PayrollPaymentCancellationInput = {
  revision: number;
  requestId: string;
  note: string;
};
export type PayrollCancelledPayment = PayrollPayment & {
  payslipId: string;
  employeeId: string;
  employeeName: string;
  currency: PayrollCurrency;
  recordedBy: string | null;
};
export type PayrollTotals = {
  grossMinor: number;
  deductionMinor: number;
  netMinor: number;
};
export type PayrollPayslip = PayrollTotals & {
  id: string;
  employeeId: string;
  employeeName: string;
  employeeCode: string;
  hasPhoto: boolean;
  branchId: string;
  branchName: string;
  currency: PayrollCurrency;
  needsBase: number;
  missingBase: number;
  paidOn: string | null;
  refundReviews: number;
  componentAmounts: Record<string, number>;
};
export type PayrollRunDetail = {
  run: PayrollRun;
  payslips: PayrollPayslip[];
  components: PayrollComponent[];
};
export type PayrollPrintType = "register" | "acknowledgment";
export type PayrollPrintData = {
  run: PayrollRun;
  businessName: string;
  preparedBy: string | null;
  approvedBy: string | null;
  components: PayrollComponent[];
  payslips: (PayrollPayslip & { payment: PayrollPayment | null })[];
};
export type PayrollLine = {
  id: string;
  code: string;
  label: string;
  direction: "earning" | "deduction";
  amountMinor: number;
  isReduction: number;
  reason: string | null;
  source: "salary" | "pos" | "commission_total" | "manual" | "refund_review";
  saleLineId: string | null;
  saleId: string | null;
  saleDocumentNumber?: string | null;
  serviceName?: string | null;
  portionName?: string | null;
  durationMin?: number | null;
  postingDate?: string | null;
  room?: string | null;
  earningBranchId: string | null;
  earningBranchName: string | null;
  originalMinor: number | null;
  originalCurrency: PayrollCurrency | null;
  exchangeRate: string | null;
};
export type PayrollRefundReview = {
  id: string;
  reversalId: string;
  amountMinor: number;
  originalMinor: number;
  originalCurrency: PayrollCurrency;
  saleId: string;
  earningBranchName: string | null;
};
export type PayrollPayslipDetail = {
  run: PayrollRun;
  payslip: PayrollPayslip;
  branches: PayrollBranch[];
  lines: PayrollLine[];
  commissionCodes: PayrollCommissionCode[];
  outstandingAdvances: PayslipAdvanceOption[];
  payment: PayrollPayment | null;
  refunds: PayrollRefundReview[];
};
export type PayrollCommissionSalesPage = {
  sales: (PayrollLine & { source: "pos" })[];
  page: number;
  pageSize: number;
  total: number;
  changed: boolean;
  amountMinor: number;
  currency: PayrollCurrency;
};
export type PayrollComponentAmount = { code: string; amountMinor: number };
export type PayrollGridEdit = {
  payslipId: string;
  amounts: PayrollComponentAmount[];
};

export type PayrollDraftAction =
  | {
      action: "advance-repayment";
      advanceId: string;
      advanceRevision: number;
      amountMinor: number;
    }
  | { action: "branch"; branchId: string }
  | { action: "recalculate-basic-salary" }
  | ({ action: "component"; reason?: string } & PayrollComponentAmount)
  | { action: "components"; amounts: PayrollComponentAmount[] }
  | { action: "reason"; lineId: string; reason: string }
  | { action: "reasons"; reasons: { lineId: string; reason: string }[] }
  | {
      action: "add";
      code: string;
      amountMinor: number;
      reason: string;
    }
  | { action: "remove"; lineId: string }
  | { action: "refund"; reviewId: string; deduct: boolean; reason: string };
