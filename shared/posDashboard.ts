export type DashboardCurrency = "USD" | "KHR";
export type DashboardTax = { name: string; rate: number | null; slot: number | null; amount_minor: number };
export type DashboardComparison = "previous" | "week" | "off";
export type DashboardSummary = {
  gross_minor: number; discounts_minor: number; refunds_minor: number; net_minor: number;
  tax_minor: number; tips_minor: number; currency_rounding_minor: number; rounding_minor: number; collected_minor: number;
  completed_count: number; refund_count: number; guests: number; covered_bills: number;
  average_minor: number; conversion_rounding_minor: number;
};
export type DashboardBreakdown = {
  id: string; name: string; net_minor: number; count: number; quantity: number;
  refund_count: number; billed_minor?: number; previous_minor?: number; original?: { currency: DashboardCurrency; amount_minor: number }[];
};
export type DashboardSale = {
  id: string; document_number: string | null; business_date: string; created_at: string;
  settled_at: string | null; updated_at: string; status: string;
  branch_id: string; profile_id: string; branch_name: string; profile_name: string;
  customer_name: string; table_label: string | null; sale_type: string; sale_type_name: string;
  currency: DashboardCurrency; total_minor: number; reporting_minor: number | null;
  reverses_sale_id: string | null; reversed_by_sale_id: string | null;
  payment_methods: string[]; reason: string | null;
};
export type DashboardReviewKind = "reversals" | "cancelled" | "merged" | "voids" | "complimentary" | "overrides" | "reopened" | "cash" | "variance";
export type DashboardReviewRow = {
  id: string; sale_id: string | null; at: string; reference: string; branch_name: string;
  profile_name: string; actor: string | null; reason: string | null; name: string | null;
  currency: DashboardCurrency | null; amount_minor: number | null;
  expected_minor?: number; declared_minor?: number;
};
export type DashboardDetail = {
  sale: DashboardSale & { subtotal_minor: number; discount_minor: number; tax_minor: number; tip_minor: number; currency_rounding_minor: number;
    guest_cover: number | null; settled_by_name: string | null; note: string | null; secondary_exchange_rate: string;
    reporting_payable_minor: number | null };
  lines: { id: string; product_name: string; portion_name: string | null; quantity: number;
    subtotal_minor: number; discount_minor: number; total_minor: number; status: string; void_reason: string | null }[];
  payments: { id: string; payment_type_name: string; currency: DashboardCurrency; amount_minor: number; entry_type: string; reference: string | null }[];
  reopens: { reopened_at: string; reopened_by_name: string | null; reason: string }[];
};
export type DashboardReport = {
  meta: { generated_at: string; timezone: string; currency: DashboardCurrency; today: string;
    from: string; to: string; comparison: DashboardComparison; previous_from: string | null; previous_to: string | null;
    branch_id: string; profile_id: string; incomplete_sales: number; unknown_hours: number };
  options: { branches: { id: string; name: string }[]; profiles: { id: string; name: string; branch_id: string }[] };
  summary: DashboardSummary; previous: DashboardSummary | null; tax_breakdown: DashboardTax[];
  trend: { label: string; net_minor: number; count: number; previous_minor: number; previous_count: number }[];
  daily_trend: DashboardReport['trend'];
  breakdowns: { sale_types: DashboardBreakdown[]; payments: DashboardBreakdown[];
    products: DashboardBreakdown[]; products_by_quantity: DashboardBreakdown[]; categories: DashboardBreakdown[];
    revenue_groups: DashboardBreakdown[]; branches: DashboardBreakdown[]; cashiers: DashboardBreakdown[]; delivery: DashboardBreakdown[] };
  live: { open_count: number; outstanding_minor: number; incomplete_sales: number; occupied_tables: number; total_tables: number;
    statuses: { status: string; count: number; amount_minor: number }[]; oldest: DashboardSale[];
    shifts: { id: string; document_number: string | null; branch_name: string; profile_name: string; cashier: string | null; opened_at: string }[] };
  controls: Record<DashboardReviewKind, number>;
  recent: DashboardSale[];
};
