import type { SupportedCurrency } from "../../utils/currency";
import type { SaleRow } from "../../utils/salesTable";
import type { SaleDocumentDuplicates } from "../../../../../shared/saleDocumentNumbers";

export type SaleDetailLine = {
  commissions?: SaleDetailCommission[];
  unit?: string | null;
  id: string;
  line_key: string | null;
  order_session?: string | null;
  product_name: string;
  product_code: string | null;
  portion_name: string | null;
  category_name: string | null;
  price_list_name: string | null;
  quantity: number;
  unit_price_minor: number;
  subtotal_minor: number;
  discount_minor: number;
  tax_minor: number;
  total_minor: number;
  status: "new" | "submitted" | "paid" | "cancelled" | "void";
  modifiers: SaleDetailModifier[];
  note: string | null;
  is_free: number | boolean;
  free_reason: string | null;
  price_change_reason: string | null;
  discount_note: string | null;
  discount_bps: number;
  void_reason: string | null;
  ordered_at: string | null;
  ordered_by_name: string | null;
};
export type SaleDetailCommission = {
  employee_id: string;
  employee_name: string | null;
  rate_type: "standard_rate" | "ot_rate";
  /** Saved commission amount in the sale currency's minor units. */
  rate: number;
  duration_min: number | null;
};
export function assignedSaleEmployees(
  line: Pick<SaleDetailLine, "commissions">,
  money: (minor: number) => string,
  t: (key: string, values?: Record<string, number>) => string,
) {
  const employees = new Map<string, {
    id: string;
    name: string;
    commissions: { type: string; label: string; duration: string; amount: string }[];
  }>();
  for (const entry of line.commissions ?? []) {
    const employee = employees.get(entry.employee_id) ?? {
      id: entry.employee_id,
      name: entry.employee_name?.trim() || entry.employee_id,
      commissions: [],
    };
    employee.commissions.push({
      type: entry.rate_type,
      label: t("saleAssignments." + entry.rate_type),
      duration: entry.duration_min == null ? "—" : t("portions.durationShort", { minutes: entry.duration_min }),
      amount: money(entry.rate),
    });
    employees.set(entry.employee_id, employee);
  }
  return [...employees.values()].map(employee => ({
    ...employee,
    commissions: employee.commissions.sort((a, b) => Number(a.type === "ot_rate") - Number(b.type === "ot_rate")),
  }));
}
export type AssignedSaleEmployee = ReturnType<typeof assignedSaleEmployees>[number];
export type SaleDetailModifier = {
  id?: string;
  label_en?: string;
  label_km?: string;
  label_zh?: string;
  name?: string;
  price_minor?: number;
  prefix?: string;
};
export type SaleDetailPayment = {
  payment_date?: string | null;
  id: string;
  payment_type_name: string;
  payment_type_id: string;
  currency: SupportedCurrency;
  entry_type: "tender" | "change" | "reversal";
  amount_minor: number;
  reference: string | null;
  cancelled_at_revision: number | null;
};
export type SaleDetail = {
  can_cancel?: boolean;
  booking?: import("../../../../../shared/bookingHost").SaleBookingSummary | null;
  duplicate_sales?: SaleDocumentDuplicates["duplicate_sales"];
  duplicate_count?: number;
  sale: SaleRow & {
    revision: number;
    activity?: import("../../../../../shared/saleActivity").SaleActivity;
    timezone: string;
    updated_by_name?: string | null;
    table_group_name: string | null;
    secondary_exchange_rate: string;
    tax_minor: number;
    tax_1_name: string | null;
    tax_2_name: string | null;
    tax_3_name: string | null;
    split_rounding_minor: number;
    bill_discount_amount_minor: number;
    bill_discount_note: string | null;
  };
  lines: SaleDetailLine[];
  voided_lines: SaleDetailLine[];
  payments: SaleDetailPayment[];
  previous_payments: SaleDetailPayment[];
  reopens: {
    paid_revision: number;
    reopened_at: string;
    reopened_by_name: string | null;
    reason: string;
  }[];
  related_sales: {
    id: string;
    document_number: string | null;
    relationship: "original" | "reversal" | "split";
  }[];
};
export type SaleTotalRow = {
  label: string;
  value: number;
  emphasis?: boolean;
  nested?: boolean;
};
export function saleDetailTotals(
  detail: SaleDetail,
  t: (key: string) => string,
): SaleTotalRow[] {
  const sale = detail.sale;
  const rows: SaleTotalRow[] = [
    { label: t("sales.columns.subtotal"), value: sale.subtotal_minor },
  ];
  if (sale.discount_minor) {
    rows.push({
      label: t("sales.columns.discount"),
      value: -sale.discount_minor,
    });
    const billDiscount = sale.bill_discount_amount_minor || 0;
    if (billDiscount) {
      const itemDiscount = sale.discount_minor - billDiscount;
      if (itemDiscount)
        rows.push({
          label: t("saleDetail.itemDiscount"),
          value: -itemDiscount,
          nested: true,
        });
      rows.push({
        label: t("saleDetail.billDiscount"),
        value: -billDiscount,
        nested: true,
      });
    }
  }
  const taxes = [
    {
      label: sale.tax_1_name || t("sales.columns.tax1"),
      value: sale.tax_1_amount,
    },
    {
      label: sale.tax_2_name || t("sales.columns.tax2"),
      value: sale.tax_2_amount,
    },
    {
      label: sale.tax_3_name || t("sales.columns.tax3"),
      value: sale.tax_3_amount,
    },
  ].filter((tax) => tax.value !== 0);
  const taxTotal = sale.tax_minor ?? sale.total_tax_amount;
  if (taxTotal) {
    rows.push({
      label:
        taxes.length === 1 && taxes[0].value === taxTotal
          ? taxes[0].label
          : t("sales.columns.tax"),
      value: taxTotal,
    });
    if (taxes.length > 1)
      rows.push(...taxes.map((tax) => ({ ...tax, nested: true })));
  }
  const rounding =
    sale.total_minor - (sale.subtotal_minor - sale.discount_minor + taxTotal);
  if (rounding) rows.push({ label: t("saleDetail.rounding"), value: rounding });
  if (sale.tip_minor || sale.currency_rounding_minor) {
    rows.push({ label: t("saleDetail.billTotal"), value: sale.total_minor });
    if (sale.tip_minor) rows.push({ label: t("sales.columns.tip"), value: sale.tip_minor });
    if (sale.currency_rounding_minor) rows.push({ label: t("sales.columns.currencyRounding"), value: sale.currency_rounding_minor });
  }
  rows.push({
    label: t(sale.tip_minor || sale.currency_rounding_minor ? "saleDetail.payable" : "saleDetail.billTotal"),
    value: sale.total_minor + sale.tip_minor + (sale.currency_rounding_minor ?? 0),
    emphasis: true,
  });
  return rows;
}
export function salePaymentTotals(payments: SaleDetailPayment[]) {
  const totals = new Map<SupportedCurrency, number>();
  for (const payment of payments)
    totals.set(
      payment.currency,
      (totals.get(payment.currency) ?? 0) + payment.amount_minor,
    );
  return [...totals].map(([currency, amount]) => ({ currency, amount }));
}
export function saleModifierLabel(
  modifier: SaleDetailModifier,
  locale: string,
) {
  const label =
    (locale === "km" ? modifier.label_km : modifier.label_en) ||
    modifier.label_en ||
    modifier.label_km ||
    modifier.label_zh ||
    modifier.name ||
    modifier.id ||
    "—";
  return [modifier.prefix, label].filter(Boolean).join(" ");
}
