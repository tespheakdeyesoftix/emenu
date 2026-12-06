type SalaryCurrency = "USD" | "KHR";

export type EmployeeSalaryChange = {
  previousAmountMinor: number | null;
  amountMinor: number;
  currency: SalaryCurrency;
  changedAt: string;
  changedByUserId: string;
  changedByName: string;
  note: string | null;
};

export type EmployeeSalary = {
  amountMinor: number | null;
  currency: SalaryCurrency;
  revision: number;
  changes: EmployeeSalaryChange[];
};
