export const SALE_SUMMARY_MAX_DAYS = 3660;

export const saleSummaryGroups = [
  "category",
  "product",
  "revenue_group",
  "sale_type",
  "date",
  "month",
  "year",
  "table_group",
  "table",
  "pos_profile",
  "cashier",
  "customer",
  "delivery_company",
] as const;
export type SaleSummaryGroup = (typeof saleSummaryGroups)[number];
export const saleSummarySortKeys = [
  "label",
  "bills",
  "quantity",
  "guest_cover",
  "gross_minor",
  "discount_minor",
  "tax_minor",
  "total_minor",
] as const;
export type SaleSummarySort = (typeof saleSummarySortKeys)[number];
export type SaleSummaryMetrics = {
  bills: number;
  quantity: number;
  guest_cover: number;
  tax_minor: number;
  total_minor: number;
  gross_minor: number;
  discount_minor: number;
  net_minor: number;
  average_minor: number;
};
export type SaleSummaryRow = SaleSummaryMetrics & { id: string; label: string };
export type SaleSummaryTotals = SaleSummaryMetrics;
export type SaleSummaryChartDay = Omit<SaleSummaryMetrics, "average_minor"> & {
  date: string;
};
export const emptySaleSummaryChartDay = (
  date: string,
): SaleSummaryChartDay => ({
  date,
  bills: 0,
  quantity: 0,
  guest_cover: 0,
  gross_minor: 0,
  discount_minor: 0,
  net_minor: 0,
  tax_minor: 0,
  total_minor: 0,
});
export type SaleSummaryFilters = {
  from: string;
  to: string;
  branch_id: string;
  profile_id: string;
  customer_id: string;
  table_id: string;
  table_group_id: string;
  sale_type: string;
  payment_type_id: string;
  revenue_group: string;
  working_day_id: string;
  shift_id: string;
  reversals: "include" | "exclude" | "only";
};
export type SaleSummaryQuery = SaleSummaryFilters & {
  output?: "print" | "export";
  group_by: SaleSummaryGroup;
  sort_by: SaleSummarySort;
  sort_dir: "asc" | "desc";
  page: number;
  page_size: number;
};
export type SaleSummaryReport = {
  meta: {
    currency: "USD" | "KHR";
    timezone: string;
    generated_at: string;
    filters: SaleSummaryFilters;
    group_by: SaleSummaryGroup;
  };
  columns: {
    key: SaleSummarySort;
    format: "text" | "number" | "money";
    sortable: boolean;
  }[];
  summary: SaleSummaryTotals;
  chart: SaleSummaryChartDay[];
  rows: SaleSummaryRow[];
  pagination: { page: number; page_size: number; total: number; pages: number };
  sort: { by: SaleSummarySort; direction: "asc" | "desc" };
};
export type SaleSummaryOptions = {
  branches: { id: string; name: string }[];
  profiles: { id: string; name: string; branch_id: string }[];
  customers: { id: string; name: string }[];
  tables: {
    id: string;
    label: string | null;
    code: string | null;
    branch_name: string;
  }[];
  table_groups: { id: string; name: string; branch_id: string }[];
  sale_types: { id: string; name: string }[];
  payment_types: { id: string; name: string }[];
  revenue_groups: { id: string; name: string }[];
  working_days: { id: string; name: string; branch_id: string }[];
  cashier_shifts: {
    id: string;
    name: string;
    branch_id: string;
    profile_id: string;
    working_day_id: string | null;
  }[];
};
