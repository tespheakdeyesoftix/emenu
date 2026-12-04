import type { SupportedCurrency } from "../../utils/currency";

export type CustomerBalance = {
  currency: SupportedCurrency;
  charged_minor: number;
  repaid_minor: number;
  balance_minor: number;
  updated_at: string;
};
export type CustomerInfo = {
  id: string;
  name: string;
  customer_code?: string | null;
  customer_group_name?: string | null;
  phone_number?: string | null;
  email?: string | null;
  address?: string | null;
  gender?: string | null;
  dob?: string | null;
  external_reference?: string | null;
  photo?: string | null;
  has_uploaded_photo?: number;
  is_membership?: number;
  is_walk_in?: number;
  allow_credit?: number;
};
export type CreditInvoice = {
  sale_id: string;
  document_number: string | null;
  business_date: string;
  created_at: string;
  currency: SupportedCurrency;
  charged_minor: number;
  repaid_minor: number;
  balance_minor: number;
};
export type CustomerRepayment = {
  id: string;
  currency: SupportedCurrency;
  amount_minor: number;
  payment_type_name: string;
  payment_date: string;
  status: "posted" | "void";
  reference: string | null;
  note: string | null;
  created_at: string;
  created_by_name: string | null;
  voided_at: string | null;
  voided_by_name: string | null;
  void_reason: string | null;
  allocations: {
    sale_id: string;
    document_number: string | null;
    amount_minor: number;
  }[];
};
export type CustomerAccountDetail = {
  customer: CustomerInfo;
  credit_balances: CustomerBalance[];
  business_date: string;
  statistics: {
    currency: SupportedCurrency;
    total_spend_minor: number;
    visit_count: number;
    last_visit: string | null;
  }[];
  recent_sales: {
    id: string;
    document_number: string | null;
    currency: SupportedCurrency;
    total_minor: number;
    tip_minor: number;
    currency_rounding_minor: number;
    created_at: string;
    status: string;
    is_reversed: number;
    reverses_sale_id: string | null;
  }[];
  repayment_payment_types: {
    id: string;
    name: string;
    currency: SupportedCurrency | null;
    payment_type_group: string;
  }[];
};

// Parse decimal text exactly; never silently round a collection amount.
export function repaymentMinor(
  value: string,
  currency: SupportedCurrency,
): number | null {
  const text = value.trim();
  if (!(currency === "USD" ? /^\d+(?:\.\d{1,2})?$/ : /^\d+$/).test(text))
    return null;
  const [whole, decimals = ""] = text.split(".");
  const amount =
    currency === "USD"
      ? Number(whole) * 100 + Number(decimals.padEnd(2, "0"))
      : Number(whole);
  return Number.isSafeInteger(amount) && amount > 0 && amount <= 100_000_000_000
    ? amount
    : null;
}
export const repaymentInput = (amount: number, currency: SupportedCurrency) =>
  currency === "USD" ? (amount / 100).toFixed(2) : String(amount);
