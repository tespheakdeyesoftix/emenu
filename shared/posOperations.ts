export type OperationKind = "working-days" | "cashier-shifts";
export type OperationReportType =
  "sales" | "transactions" | "products" | "cash-drawer";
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
  billed_minor: number;
  guests: number;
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

export type OperationReportBill = {
  id: string;
  document_number: string | null;
  currency: OperationCurrency;
  total_minor: number;
  discount_minor: number;
  tip_minor: number;
  currency_rounding_minor: number;
  at: string;
  status: string;
  reverses_sale_id: string | null;
  reason: string | null;
};

export type OperationSummaryReport = {
  kind: OperationKind;
  record: OperationRecord;
  profiles: string[];
  sales: OperationSalesTotal[];
  taxes: {
    currency: OperationCurrency;
    name: string;
    rate: number | null;
    slot: number | null;
    amount_minor: number;
  }[];
  revenue_groups: {
    id: string;
    name: string;
    currency: OperationCurrency;
    amount_minor: number;
  }[];
  payments: OperationDetail["summary"]["payments"];
  transactions: OperationReportBill[];
  void_bills: OperationReportBill[];
  products?: OperationProductSummary[];
  cash_drawers?: OperationCashDrawer[];
  cash_movements?: OperationCashMovement[];
};

export type OperationProductSummary = {
  currency: OperationCurrency;
  category_id: string | null;
  category_name: string | null;
  product_id: string;
  product_name: string;
  portion_id: string | null;
  portion_name: string | null;
  quantity_units: number;
  subtotal_minor: number;
  modifiers: {
    id?: string;
    label?: string;
    label_en?: string;
    label_km?: string;
    label_zh?: string;
  }[];
};

export type OperationCashDrawer = {
  shift_id: string;
  shift_number: string | null;
  profile_name: string;
  payment_type_id: string;
  payment_type_name: string;
  currency: OperationCurrency;
  opening_minor: number;
  sales_minor: number;
  cash_in_minor: number;
  cash_out_minor: number;
  expected_minor: number;
  declared_minor: number | null;
  variance_minor: number | null;
  note: string | null;
};

export type OperationCashMovement = {
  id: string;
  shift_id: string;
  shift_number: string | null;
  profile_name: string;
  payment_type_name: string;
  currency: OperationCurrency;
  kind: "opening" | "cash_in" | "cash_out";
  amount_minor: number;
  created_at: string;
  reason: string | null;
};
