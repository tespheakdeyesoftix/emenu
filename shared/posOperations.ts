export type OperationKind = "working-days" | "cashier-shifts";
export type OperationCurrency = "USD" | "KHR";
export type OperationRecord = {
  id: string;
  document_number: string | null;
  branch_id: string;
  branch_name: string;
  business_date: string;
  timezone: string;
  opened_at: string;
  opened_by_name: string | null;
  closed_at: string | null;
  closed_by_name: string | null;
  base_currency: OperationCurrency;
  profile_id?: string;
  profile_name?: string;
  working_day_id?: string | null;
  working_day_number?: string | null;
  exchange_rate?: number | string;
  note?: string | null;
  shift_count?: number;
  open_shift_count?: number;
  variance_rows?: number;
};
export type OperationsPage = {
  records: OperationRecord[];
  total: number;
  page: number;
  page_size: number;
  has_more: boolean;
};
export type OperationOptions = {
  branches: { id: string; name: string }[];
  profiles: { id: string; name: string; branch_id: string }[];
};
export type OperationSalesTotal = {
  currency: OperationCurrency;
  exchange_rate: number;
  amount_minor: number;
  tip_minor: number;
  currency_rounding_minor: number;
  paid_bills: number;
  refunds_minor: number;
  refund_count: number;
  subtotal_minor: number;
  discount_minor: number;
  tax_minor: number;
};
export type OperationCount = {
  shift_id?: string;
  payment_type_id: string;
  payment_type_name: string;
  currency: OperationCurrency;
  expected_minor: number;
  declared_minor?: number;
  variance_minor?: number;
  opening_minor?: number;
  sales_minor?: number;
  cash_in_minor?: number;
  cash_out_minor?: number;
  note?: string | null;
};
export type OperationDetail = {
  record: OperationRecord;
  summary: {
    sales: OperationSalesTotal[];
    payments: {
      payment_type_id: string;
      payment_type_name: string;
      currency: OperationCurrency;
      amount_minor: number;
    }[];
    cash: { currency: OperationCurrency; kind: string; amount_minor: number }[];
    closing_counts: OperationCount[];
    drawer_counts: OperationCount[];
    shifts: OperationRecord[];
    movements: {
      id: string;
      kind: string;
      currency: OperationCurrency;
      amount_minor: number;
      created_at: string;
      created_by_name: string | null;
      reason: string | null;
    }[];
    open_bills: {
      id: string;
      profile_name: string;
      customer_name: string;
      table_code: string | null;
      table_label: string | null;
      currency: OperationCurrency;
      total_minor: number;
    }[];
  };
};
