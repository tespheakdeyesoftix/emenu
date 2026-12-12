export const employeeCommissionSummaryEndpoint =
  "/api/admin/employees/reports/commission-summary";
export const employeeCommissionSummaryOptionsEndpoint = `${employeeCommissionSummaryEndpoint}/options`;
export const employeeCommissionDetailsEndpoint = `${employeeCommissionSummaryEndpoint}/details`;
export const employeeCommissionKpisEndpoint = `${employeeCommissionSummaryEndpoint}/employee-kpis`;
export const employeeCommissionDetailPageSize = 20;
export const employeeCommissionRateTypes = [
  "standard_rate",
  "ot_rate",
] as const;
export type EmployeeCommissionRate =
  (typeof employeeCommissionRateTypes)[number];

export type EmployeeCommissionBreakdown = {
  standardMinor: number;
  otMinor: number;
};

export type EmployeeCommissionKpis = {
  currency: "USD" | "KHR";
  date: string;
  monthStart: string;
  today: EmployeeCommissionBreakdown;
  monthToDate: EmployeeCommissionBreakdown;
  unpaid: EmployeeCommissionBreakdown;
};

export const employeeCommissionDetailColumns = [
  "service",
  "createdAt",
  "rate",
  "portion",
  "minutes",
  "serviceMinor",
  "commissionMinor",
  "included",
] as const;
export type EmployeeCommissionDetailColumn =
  (typeof employeeCommissionDetailColumns)[number];
export type EmployeeCommissionDetailSort = {
  by: EmployeeCommissionDetailColumn;
  direction: "asc" | "desc";
};
export const defaultEmployeeCommissionDetailSort: EmployeeCommissionDetailSort =
  { by: "createdAt", direction: "asc" };

export const employeeCommissionMetrics = [
  "employees",
  "sessions",
  "minutes",
  "standard_minor",
  "overtime_minor",
  "commission_minor",
  "service_minor",
  "included_minor",
  "pending_minor",
] as const;

export type EmployeeCommissionMetric =
  (typeof employeeCommissionMetrics)[number];
export type EmployeeCommissionFigures = Record<
  EmployeeCommissionMetric,
  number
>;
export type EmployeeCommissionRow = EmployeeCommissionFigures & {
  id: string;
  label: string;
  code: string;
};
export type EmployeeCommissionFilters = {
  from: string;
  to: string;
  branchId: string;
};
export type EmployeeCommissionReport = {
  filters: EmployeeCommissionFilters;
  currency: "USD" | "KHR";
  timezone: string;
  generatedAt: string;
  totals: EmployeeCommissionFigures;
  rows: EmployeeCommissionRow[];
  interval: "date" | "month";
  chart: (EmployeeCommissionFigures & { period: string })[];
};

export type EmployeeCommissionDetailRow = {
  id: string;
  date: string;
  createdAt: string;
  service: string | null;
  portion: string | null;
  minutes: number | null;
  rate: EmployeeCommissionRate;
  serviceMinor: number;
  commissionMinor: number;
  included: boolean;
};

export type EmployeeCommissionDetails = {
  currency: EmployeeCommissionReport["currency"];
  timezone: string;
  rows: EmployeeCommissionDetailRow[];
  total: number;
  page: number;
  pages: number;
};
