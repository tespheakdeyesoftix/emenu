import type { PayrollBranch, PayrollCurrency } from "./employeePayroll";

export const salaryAdvanceEndpoint = "/api/admin/employees/salary-advances";
export const salaryAdvanceComponentCode = "SALARY_DEDUCTION";

export type SalaryAdvance = {
  id: string;
  employeeId: string;
  employeeName: string;
  employeeCode: string;
  branchId: string;
  branchName: string;
  currency: PayrollCurrency;
  amountMinor: number;
  paidMinor: number;
  scheduledMinor: number;
  advancedOn: string;
  reason: string | null;
  paymentTypeId: string | null;
  paymentTypeName: string | null;
  revision: number;
};

export type PayslipAdvanceOption = Pick<
  SalaryAdvance,
  "id" | "advancedOn" | "branchName" | "reason" | "revision" | "scheduledMinor"
> & { remainingMinor: number };

export type AdvanceRepaymentMethod =
  "cash" | "bank_transfer" | "other" | "payroll";
export type AdvanceRepayment = {
  id: string;
  amountMinor: number;
  method: AdvanceRepaymentMethod;
  status: "paid" | "scheduled" | "cancelled";
  paidOn: string | null;
  reference: string | null;
  paymentTypeId: string | null;
  paymentTypeName: string | null;
  runId: string | null;
  periodStart: string | null;
};

export type AdvancePayrollChoice = {
  payslipId: string;
  periodStart: string;
  periodEnd: string;
  branchName: string;
  netMinor: number;
};

export type SalaryAdvanceDetail = {
  advance: SalaryAdvance;
  repayments: AdvanceRepayment[];
  payroll: AdvancePayrollChoice[];
};

export type SalaryAdvanceOptions = {
  currency: PayrollCurrency;
  paymentTypes: {
    id: string;
    name: string;
    currency: PayrollCurrency | null;
  }[];
  branches: PayrollBranch[];
  employees: {
    id: string;
    name: string;
    code: string;
    primaryBranchId: string;
    branchIds: string[];
  }[];
};
