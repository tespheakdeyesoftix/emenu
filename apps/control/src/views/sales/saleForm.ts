import type {
  ProfileConfig,
  PosTaxRule,
} from "../../../../../shared/posProfile";
import type { SaleType } from "../../../../../shared/saleTypes";
import type { SupportedCurrency } from "../../utils/currency";
import type { ManagedDocumentSeries } from "../../../../../shared/managedDocumentSeries";
import type { SaleDocumentDuplicates } from "../../../../../shared/saleDocumentNumbers";
import type {
  SaleActivity,
  SaleAttachment,
  PendingSaleComment,
} from "../../../../../shared/saleActivity";

export type SaleChoice = { id: string; name: string };
export type SaleFormOptions = {
  document_series: ManagedDocumentSeries[];
  branches: (SaleChoice & { is_default: number })[];
  profiles: (SaleChoice & { branch_id: string; branch_name: string })[];
  customers: (SaleChoice & {
    phone_number: string | null;
    is_walk_in: number;
  })[];
};
export type SaleFormContext = {
  commission_rates?: SaleCommissionRateSettings;
  branch_id: string;
  secondary_exchange_rate: number;
  payment_types: (SaleChoice & {
    currency: SupportedCurrency | null;
    kind: string;
  })[];
  working_days: {
    id: string;
    document_number: string | null;
    business_date: string;
  }[];
  cashier_shifts: {
    id: string;
    document_number: string | null;
    profile_id: string;
    profile_name: string;
    working_day_id: string | null;
  }[];
  config: ProfileConfig;
  taxes: {
    tax_rules: PosTaxRule[];
    default_tax_rule_id: string | null;
    tax_mode: string;
    tax_rate_bps: number;
  };
  currency: SupportedCurrency;
  business_date: string;
  unavailable: string;
  sale_types: SaleType[];
  tables: { id: string; code: string; label: string; group_name: string }[];
  delivery_companies: SaleChoice[];
};
export type SaleModifierOption = {
  id: string;
  label_km: string;
  label_en: string;
  label_zh: string;
  prefix: string;
  price_minor: number;
};
export type SaleModifierGroup = {
  id: string;
  label_km: string;
  label_en: string;
  label_zh: string;
  required: boolean;
  multiple: boolean;
  options: SaleModifierOption[];
};
export type SaleProduct = {
  require_select_employee?: boolean;
  service_duration_min?: number | null;
  unit?: string;
  image_url?: string | null;
  allow_free?: boolean;
  id: string;
  code: string | null;
  name: string;
  name_km: string;
  name_en: string;
  name_zh: string;
  price_minor: number;
  price_list_id: string;
  allow_discount: boolean;
  allow_change_price: boolean;
  is_open_product: boolean;
  portions: {
    unit?: string;
    id: string;
    label: string;
    label_km: string;
    label_en: string;
    label_zh?: string;
    duration_min?: number | null;
    price_minor: number;
    price_list_id: string;
  }[];
  modifier_groups: SaleModifierGroup[];
};
export type SaleFormCommission = {
  employeeId: string;
  employeeName: string;
  rateType: "standard_rate" | "ot_rate";
  amount: string | number;
  durationMin: number | null;
  note?: string | null;
};
export type SaleCommissionRateSettings = {
  currency: SupportedCurrency;
  standard_rates: {
    label: string;
    duration_min: number;
    rate_minor: number | null;
  }[];
  overtime_rates: {
    label: string;
    duration_min: number;
    rate_minor: number | null;
  }[];
};
export type SaleAssignmentEmployee = { id: string; name: string; code: string };
export type SaleFormLine = {
  requireSelectEmployee?: boolean;
  serviceDurationMin?: number | null;
  commissions?: SaleFormCommission[];
  unit: string;
  key: string;
  productId: string;
  productName: string;
  productCode: string | null;
  product?: SaleProduct;
  portionId: string;
  portionName: string | null;
  quantity: string | number;
  price: string | number;
  priceListId: string | null;
  basePriceOverride: number | null;
  modifierIds: string[];
  discount: string | number;
  discountMode: "amount" | "percent";
  discountPercent: string | number;
  discountBps: number | null;
  discountNote: string;
  note: string;
  priceReason: string;
  isFree: boolean;
  freeReason: string;
  orderedAt?: string;
  orderSession?: string;
};
export type SaleFormDraft = {
  attachments: SaleAttachment[];
  newComments: PendingSaleComment[];
  documentSeriesId: string;
  documentNumber: string;
  branchId: string;
  workingDayId: string;
  shiftId: string;
  payments: SalePaymentDraft[];
  profileId: string;
  customerId: string;
  tableId: string;
  saleType: string;
  deliveryCompany: string;
  postingDate: string;
  guests: string | number;
  taxRuleId: string;
  applyTax: boolean;
  billDiscountMode: "none" | "amount" | "percent";
  billDiscountValue: string | number;
  billDiscountNote: string;
  note: string;
  lines: SaleFormLine[];
};
export type SaleFormRecord = {
  created_source?: "pos" | "admin";
  activity?: SaleActivity;
  secondary_exchange_rate?: string;
  document_series_id?: string | null;
  duplicate_sales?: SaleDocumentDuplicates["duplicate_sales"];
  duplicate_count?: number;
  branch_id: string;
  working_day_id: string | null;
  shift_id: string | null;
  origin: "pos" | "admin";
  paid_minor: number;
  balance_minor: number;
  payment_status: SalePaymentStatus;
  payments: SalePaymentRecord[];
  id: string;
  document_number: string | null;
  profile_id: string | null;
  revision: number;
  status: string;
  currency: SupportedCurrency;
  tax_mode?: string;
  business_date: string;
  customer_id: string;
  table_id: string | null;
  sale_type: string;
  delivery_company: string | null;
  guest_cover: number | null;
  note: string | null;
  bill_discount: {
    amount_minor?: number;
    percent_bps?: number;
    note: string;
  } | null;
  receipt: { tax_rule_id?: string; apply_tax?: boolean };
  reverses_sale_id: string | null;
  lines: {
    require_select_employee?: boolean | number;
    service_duration_min?: number | null;
    commissions?: {
      employee_id: string;
      employee_name?: string;
      rate_type: "standard_rate" | "ot_rate";
      rate: number;
      duration_min: number | null;
      note?: string | null;
    }[];
    unit: string | null;
    line_key: string | null;
    product_id: string;
    product_name: string;
    product_code: string | null;
    portion_id: string | null;
    portion_name: string | null;
    price_list_id: string | null;
    quantity: number;
    unit_price_minor: number;
    base_price_override_minor: number | null;
    modifiers: SaleModifierOption[];
    discount_minor: number;
    discount_bps: number | null;
    discount_note: string | null;
    note: string | null;
    price_change_reason: string | null;
    is_free: boolean;
    free_reason: string | null;
    ordered_at: string;
    order_session: string;
  }[];
};
export type SaleFormQuote = {
  bill_discount_base_minor?: number;
  paid_minor: number;
  balance_minor: number;
  payment_status: SalePaymentStatus;
  lines: {
    line_key: string;
    allow_discount?: number;
    unit_price_minor: number;
    total_minor: number;
    subtotal_minor: number;
    discount_minor: number;
  }[];
  totals: {
    payable_minor: number;
    subtotal_minor: number;
    discount_minor: number;
    tax_minor: number;
    total_minor: number;
  };
};
export type SalePaymentStatus = "unpaid" | "partially_paid" | "paid";
export type SalePaymentDraft = {
  key: string;
  paymentTypeId: string;
  currency: SupportedCurrency;
  amount: string | number;
  paymentDate: string;
  reference: string;
};
export type SalePaymentRecord = {
  id: string;
  payment_type_id: string;
  payment_type_name: string;
  currency: SupportedCurrency;
  amount_minor: number;
  payment_date: string;
  reference: string | null;
};
export const saleAmountScale = (currency: SupportedCurrency) =>
  currency === "USD" ? 100 : 1;
export const saleInputAmount = (minor: number, currency: SupportedCurrency) =>
  minor / saleAmountScale(currency);
// Keep calendar dates date-only so local timezone conversion cannot shift the day.
export function validSaleDate(value: string) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value) || value.startsWith("0000-"))
    return false;
  const date = new Date(value + "T00:00:00Z");
  return (
    Number.isFinite(date.valueOf()) && date.toISOString().slice(0, 10) === value
  );
}
export function saleMinorAmount(
  value: string | number,
  currency: SupportedCurrency,
) {
  if (value === "" || !Number.isFinite(Number(value))) return NaN;
  return Math.round(Number(value) * saleAmountScale(currency));
}
export function emptySaleLine(): SaleFormLine {
  return {
    key: crypto.randomUUID(),
    requireSelectEmployee: false,
    serviceDurationMin: null,
    commissions: [],
    unit: "",
    productId: "",
    productName: "",
    productCode: null,
    portionId: "",
    portionName: null,
    quantity: 1,
    price: 0,
    priceListId: null,
    basePriceOverride: null,
    modifierIds: [],
    discount: 0,
    discountMode: "amount",
    discountPercent: 0,
    discountBps: null,
    discountNote: "",
    note: "",
    priceReason: "",
    isFree: false,
    freeReason: "",
  };
}
export function saleLinePayload(
  line: SaleFormLine,
  currency: SupportedCurrency,
) {
  return {
    line_key: line.key,
    ...(line.commissions === undefined
      ? {}
      : {
          commissions: line.commissions.map((row) => ({
            employee_id: row.employeeId,
            rate_type: row.rateType,
            rate: saleMinorAmount(row.amount, currency),
            duration_min: row.durationMin ?? line.serviceDurationMin ?? null,
            note: row.note || null,
          })),
        }),
    unit: line.unit || null,
    product_id: line.productId,
    product_name: line.productName,
    portion_id: line.portionId || null,
    price_list_id: line.priceListId,
    quantity: Number(line.quantity),
    base_price_override_minor: line.basePriceOverride,
    modifier_ids: line.modifierIds,
    discount_minor: line.discountBps
      ? 0
      : saleMinorAmount(line.discount, currency),
    discount_bps: line.discountBps,
    discount_note: line.discountNote || null,
    note: line.note || null,
    price_change_reason: line.priceReason || null,
    is_free: line.isFree,
    free_reason: line.freeReason || null,
    ...(line.orderedAt ? { ordered_at: line.orderedAt } : {}),
    ...(line.orderSession ? { order_session: line.orderSession } : {}),
  };
}
export function validSaleLine(line: SaleFormLine, currency: SupportedCurrency) {
  const qty = Number(line.quantity);
  const price = saleMinorAmount(line.price, currency);
  const discount = saleMinorAmount(line.discount, currency);
  return (
    Boolean(line.productId) &&
    Number.isFinite(qty) &&
    qty >= 0.001 &&
    qty <= 999 &&
    Math.round(qty * 1000) / 1000 === qty &&
    Number.isSafeInteger(price) &&
    price >= 0 &&
    Number.isSafeInteger(discount) &&
    discount >= 0 &&
    Number(line.discount) >= 0 &&
    (line.discountMode !== "percent" ||
      (line.discountPercent !== "" &&
        Number.isFinite(Number(line.discountPercent)) &&
        Number(line.discountPercent) >= 0 &&
        Number(line.discountPercent) <= 100)) &&
    (line.discountBps == null ||
      (Number.isInteger(line.discountBps) &&
        line.discountBps > 0 &&
        line.discountBps <= 10000)) &&
    (!line.isFree || (discount === 0 && line.discountBps == null)) &&
    (!line.product?.portions.length || Boolean(line.portionId)) &&
    (!line.product?.is_open_product || Boolean(line.productName.trim())) &&
    (line.product?.modifier_groups ?? []).every((group) => {
      const count = group.options.filter((option) =>
        line.modifierIds.includes(option.id),
      ).length;
      return (!group.required || count > 0) && (group.multiple || count <= 1);
    })
  );
}
