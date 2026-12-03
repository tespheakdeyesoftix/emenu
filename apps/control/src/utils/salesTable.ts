import type { SupportedCurrency } from "./currency";

export type SaleRow = {
  created_source?: "pos" | "admin";
  origin?: "pos" | "admin";
  payment_status?: "unpaid" | "partially_paid" | "paid";
  paid_minor?: number;
  balance_minor?: number;
  id: string;
  document_number: string | null;
  business_date: string;
  profile_name: string;
  branch_name: string;
  customer_name: string;
  table_label: string | null;
  table_code: string | null;
  status: "open" | "submitted" | "bill_requested" | "paid" | "cancelled";
  sale_type_name: string;
  delivery_company_name: string | null;
  currency: SupportedCurrency;
  subtotal_minor: number;
  discount_minor: number;
  total_tax_amount: number;
  tax_1_amount: number;
  tax_2_amount: number;
  tax_3_amount: number;
  tip_minor: number;
  currency_rounding_minor?: number;
  total_minor: number;
  tax_mode: string;
  tax_rate_bps: number;
  guest_cover: number | null;
  working_day_number: string | null;
  cashier_shift_number: string | null;
  created_by_name: string | null;
  settled_by_name: string | null;
  created_at: string;
  updated_at: string;
  settled_at: string | null;
  note: string | null;
  reason: string | null;
  reverses_sale_id: string | null;
  reversed_by_sale_id: string | null;
};

type ColumnGroup = "sale" | "people" | "amounts" | "dates";
type ColumnKind = "text" | "reference" | "date" | "datetime" | "money" | "status" | "relative" | "number";
type ColumnDefinition = { key: keyof SaleRow | "sale_id" | "activity_at"; label: string; group: ColumnGroup; kind: ColumnKind; width: number; defaultVisible?: boolean };
export const saleColumnDefinitions = [
  { key: "id", label: "pages.orders.reference", group: "sale", kind: "reference", width: 118, defaultVisible: true },
  { key: "business_date", label: "selling.businessDate", group: "dates", kind: "date", width: 108, defaultVisible: true },
  { key: "profile_name", label: "selling.profile", group: "people", kind: "text", width: 170, defaultVisible: true },
  { key: "branch_name", label: "sales.columns.branch", group: "people", kind: "text", width: 160 },
  { key: "customer_name", label: "selling.customer", group: "people", kind: "text", width: 130, defaultVisible: true },
  { key: "table_label", label: "pages.orders.table", group: "people", kind: "text", width: 80, defaultVisible: true },
  { key: "table_code", label: "sales.columns.tableCode", group: "people", kind: "text", width: 100 },
  { key: "guest_cover", label: "sales.columns.guests", group: "people", kind: "number", width: 90 },
  { key: "sale_type_name", label: "saleTypes.saleType", group: "sale", kind: "text", width: 110, defaultVisible: true },
  { key: "delivery_company_name", label: "sales.columns.deliveryCompany", group: "sale", kind: "text", width: 160 },
  { key: "status", label: "pages.orders.status", group: "sale", kind: "status", width: 110, defaultVisible: true },
  { key: "created_source", label: "saleForm.createdSource", group: "sale", kind: "text", width: 120 },
  { key: "currency", label: "sales.columns.currency", group: "amounts", kind: "text", width: 85 },
  { key: "subtotal_minor", label: "sales.columns.subtotal", group: "amounts", kind: "money", width: 120 },
  { key: "discount_minor", label: "sales.columns.discount", group: "amounts", kind: "money", width: 115 },
  { key: "total_tax_amount", label: "sales.columns.tax", group: "amounts", kind: "money", width: 115 },
  { key: "tax_1_amount", label: "sales.columns.tax1", group: "amounts", kind: "money", width: 115 },
  { key: "tax_2_amount", label: "sales.columns.tax2", group: "amounts", kind: "money", width: 115 },
  { key: "tax_3_amount", label: "sales.columns.tax3", group: "amounts", kind: "money", width: 115 },
  { key: "currency_rounding_minor", label: "sales.columns.currencyRounding", group: "amounts", kind: "money", width: 145 },
  { key: "tip_minor", label: "sales.columns.tip", group: "amounts", kind: "money", width: 110 },
  { key: "total_minor", label: "pages.orders.total", group: "amounts", kind: "money", width: 120, defaultVisible: true },
  { key: "working_day_number", label: "sales.columns.workingDay", group: "sale", kind: "text", width: 160 },
  { key: "cashier_shift_number", label: "sales.columns.cashierShift", group: "sale", kind: "text", width: 160 },
  { key: "created_by_name", label: "sales.columns.createdBy", group: "people", kind: "text", width: 150 },
  { key: "settled_by_name", label: "sales.columns.closedBy", group: "people", kind: "text", width: 150 },
  { key: "created_at", label: "sales.columns.createdAt", group: "dates", kind: "datetime", width: 180 },
  { key: "updated_at", label: "sales.columns.updatedAt", group: "dates", kind: "datetime", width: 180 },
  { key: "settled_at", label: "sales.columns.closedAt", group: "dates", kind: "datetime", width: 180 },
  { key: "note", label: "sales.columns.note", group: "sale", kind: "text", width: 220 },
  { key: "reason", label: "sales.columns.reason", group: "sale", kind: "text", width: 220 },
  { key: "sale_id", label: "sales.columns.saleId", group: "sale", kind: "reference", width: 130 },
  // Default to the relative close/create time last; users may rearrange columns.
  { key: "activity_at", label: "sales.columns.activity", group: "dates", kind: "relative", width: 124, defaultVisible: true },
] satisfies ColumnDefinition[];
export type SaleColumnKey = (typeof saleColumnDefinitions)[number]["key"];
export const defaultSaleColumns = saleColumnDefinitions.filter(column => "defaultVisible" in column && column.defaultVisible).map(column => column.key);

const saleColumnLookup = new Map(saleColumnDefinitions.map(column => [column.key, column]));

export function orderedSaleColumns(keys: readonly SaleColumnKey[]) {
  return keys.flatMap(key => {
    const column = saleColumnLookup.get(key);
    return column ? [column] : [];
  });
}

export function normalizeSaleColumns(value: unknown): SaleColumnKey[] {
  if (!Array.isArray(value)) return [...defaultSaleColumns];
  const known = [...new Set(value.filter((key): key is SaleColumnKey =>
    typeof key === "string" && saleColumnLookup.has(key as SaleColumnKey),
  ))];
  return known.length ? known : [...defaultSaleColumns];
}

export function moveSaleColumn(keys: readonly SaleColumnKey[], key: SaleColumnKey, direction: -1 | 1): SaleColumnKey[] {
  const result = [...keys];
  const index = result.indexOf(key);
  const target = index + direction;
  if (index < 0 || target < 0 || target >= result.length) return result;
  [result[index], result[target]] = [result[target], result[index]];
  return result;
}

export function displaySaleStatus(sale: SaleRow) {
  return sale.reverses_sale_id ? "reversal" : sale.reversed_by_sale_id ? "reversed" : sale.status;
}
export function saleActivityTimestamp(sale: Pick<SaleRow, "settled_at" | "created_at">) {
  return sale.settled_at || sale.created_at;
}
export function parseSaleTimestamp(value: string | null | undefined): Date | null {
  if (!value) return null;
  // D1's CURRENT_TIMESTAMP and timezone-free API timestamps are stored in UTC.
  const normalized = /^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2}(?:\.\d+)?$/.test(value) ? value.replace(" ", "T") + "Z" : value;
  const date = new Date(normalized);
  return Number.isNaN(date.getTime()) ? null : date;
}
export function formatBusinessDate(value: string) {
  const parts = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  return parts ? parts[3] + "/" + parts[2] + "/" + parts[1] : value || "—";
}
export function formatSaleTimestamp(value: string | null | undefined, timeZone: string) {
  const date = parseSaleTimestamp(value);
  if (!date) return "";
  return new Intl.DateTimeFormat("en-GB", { timeZone, dateStyle: "short", timeStyle: "medium", hourCycle: "h23" }).format(date);
}
export function saleTimeAgo(sale: Pick<SaleRow, "settled_at" | "created_at">, now: number, locale: string) {
  const date = parseSaleTimestamp(saleActivityTimestamp(sale));
  if (!date) return "—";
  const seconds = (date.getTime() - now) / 1000;
  const absolute = Math.abs(seconds);
  const [divisor, unit]: [number, Intl.RelativeTimeFormatUnit] = absolute < 60 ? [1, "second"]
    : absolute < 3600 ? [60, "minute"] : absolute < 86400 ? [3600, "hour"]
    : absolute < 2592000 ? [86400, "day"] : absolute < 31536000 ? [2592000, "month"] : [31536000, "year"];
  const amount = Math.round(seconds / divisor);
  return new Intl.RelativeTimeFormat(locale === "km" ? "km-KH" : "en", { numeric: "auto" }).format(amount === 0 ? 0 : amount, unit);
}

export function saleColumnValue(sale: SaleRow, key: SaleColumnKey, translate: (key: string) => string, timeZone: string): string | number {
  const column = saleColumnDefinitions.find(item => item.key === key)!;
  if (key === "id") return sale.document_number?.trim() || sale.id;
  if (key === "sale_id") return sale.id;
  if (key === "activity_at") return formatSaleTimestamp(saleActivityTimestamp(sale), timeZone);
  if (key === "status") return translate("selling.statuses." + displaySaleStatus(sale));
  if (key === "created_source") return sale.created_source ? translate("saleForm.sources." + sale.created_source) : "—";
  if (key === "business_date") return formatBusinessDate(sale.business_date);
  if (key === "table_label") return sale.table_label || sale.table_code || "";
  const value = sale[key as keyof SaleRow];
  if (column.kind === "datetime") return formatSaleTimestamp(value as string | null, timeZone);
  if (column.kind === "money") return Number(value ?? 0) / (sale.currency === "USD" ? 100 : 1);
  return value ?? "";
}

export type SalesPage = { sales: SaleRow[]; page: number; total: number; has_more: boolean };
export async function collectSaleExportRows(fetchPage: (page: number) => Promise<SalesPage>, signal: AbortSignal, progress: (count: number) => void): Promise<SaleRow[]> {
  const rows: SaleRow[] = [];
  const ids = new Set<string>();
  let expectedTotal: number | undefined;
  for (let page = 1; ; page++) {
    signal.throwIfAborted();
    const result = await fetchPage(page);
    signal.throwIfAborted();
    expectedTotal ??= result.total;
    if (result.page !== page || result.total !== expectedTotal || (!result.sales.length && result.has_more)) throw new Error("SALES_EXPORT_CHANGED");
    for (const sale of result.sales) {
      if (ids.has(sale.id)) throw new Error("SALES_EXPORT_CHANGED");
      ids.add(sale.id); rows.push(sale);
    }
    progress(rows.length);
    if (!result.has_more) {
      if (rows.length !== expectedTotal) throw new Error("SALES_EXPORT_CHANGED");
      return rows;
    }
  }
}
