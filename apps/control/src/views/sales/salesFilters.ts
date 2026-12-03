import type { DateRangeValue, SelectOption } from "frappe-ui";
export type SalesFilterValues = {
  dateRange: DateRangeValue;
  status: string;
  createdSource: string;
  customerId: string;
  tableId: string;
  branchId: string;
  profileId: string;
  saleType: string;
  paymentTypeId: string;
  sort: string;
};
export type SalesFilterKey = keyof SalesFilterValues;
export type SalesFilterChoices = Record<
  Exclude<SalesFilterKey, "dateRange">,
  SelectOption[]
>;
export const salesFilterWidths: Record<SalesFilterKey, number> = {
  dateRange: 224,
  status: 128,
  createdSource: 152,
  customerId: 144,
  tableId: 120,
  branchId: 160,
  profileId: 176,
  saleType: 144,
  paymentTypeId: 176,
  sort: 160,
};
// Prefer the existing quick filters. Additional settings move out first as space narrows.
export const salesFilterPriority: SalesFilterKey[] = [
  "dateRange",
  "status",
  "createdSource",
  "customerId",
  "tableId",
  "sort",
  "branchId",
  "profileId",
  "saleType",
];
export const salesFilterOrder: SalesFilterKey[] = [
  "dateRange",
  "status",
  "createdSource",
  "customerId",
  "tableId",
  "branchId",
  "profileId",
  "saleType",
  "paymentTypeId",
  "sort",
];

export type FilterOptions = {
  customers: { id: string; name: string }[];
  tables: {
    id: string;
    code: string | null;
    label: string | null;
    branch_name: string;
  }[];
  branches: { id: string; name: string }[];
  profiles: { id: string; name: string; branch_id: string }[];
  sale_types: { id: string; name: string }[];
  payment_types: { id: string; name: string; currency: string | null }[];
};

export const salesFilterLabels: Record<SalesFilterKey, string> = {
  dateRange: "sales.dateRange",
  status: "pages.orders.status",
  createdSource: "saleForm.createdSource",
  customerId: "selling.customer",
  tableId: "pages.orders.table",
  branchId: "salesDashboard.branch",
  profileId: "salesDashboard.register",
  saleType: "salesDashboard.saleType",
  paymentTypeId: "sales.paymentType",
  sort: "sales.sortBy",
};
