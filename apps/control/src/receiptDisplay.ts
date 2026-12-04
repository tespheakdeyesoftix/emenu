import { exchangeRateLabel } from "../exchangeRate";
import dayjs from "dayjs";
import utc from "dayjs/plugin/utc";
import timezone from "dayjs/plugin/timezone";
import { currencyMask, type ReceiptFormats } from "../receiptFormats";

dayjs.extend(utc);
dayjs.extend(timezone);

export type FieldValues = Record<string, string>;
const dateField = /(?:_at|\.business_date|\.posting_date)$/;
const amountField =
  /(?:_minor|\.tax_[123]_amount|\.total_tax_amount|\.total_amount)$/;
const aliasSource: Record<string, string> = {
  "sale.subtotal": "sale.subtotal_minor",
  "sale.discount": "sale.discount_minor",
  "sale.tax": "sale.tax_minor",
  "sale.total": "sale.total_minor",
  "payment.amount": "payment.amount_minor",
};

// Render from the saved transaction, including its exchange rate and tender currency.
export function receiptFieldFormatter(
  sale: FieldValues,
  formats: ReceiptFormats,
): (key: string, row: FieldValues) => string {
  const mask = formats.currency_format
    ? currencyMask(formats.currency_format)
    : undefined;
  const number = mask
    ? new Intl.NumberFormat("en-US", mask.options)
    : undefined;
  const base = sale["sale.currency"];
  const rate = Number(sale["sale.secondary_exchange_rate"]);
  return (key, row) => {
    const original = row[key] ?? "";
    if (!original) return "";
    if (key === "sale.secondary_exchange_rate") return exchangeRateLabel(original, base);
    if (key === "business.secondary_exchange_rate") return exchangeRateLabel(original, sale["business.currency"]);
    if (key === "cashier_shift.exchange_rate") return exchangeRateLabel(original, sale["cashier_shift.base_currency"]);
    if (formats.date_format && (key === "bill.date" || dateField.test(key))) {
      const raw =
        key === "bill.date"
          ? sale["sale.settled_at"] ||
            sale["sale.updated_at"] ||
            sale["sale.created_at"]
          : original;
      const parsed = dayjs.utc(raw);
      if (!raw || !parsed.isValid()) return "";
      const calendarOnly = /^\d{4}-\d{2}-\d{2}$/.test(raw);
      const zone = sale["business.timezone"] || "UTC";
      const date = calendarOnly ? dayjs.tz(raw, zone) : parsed.tz(zone);
      return date.locale("en").format(formats.date_format);
    }
    if (!mask || !number) return original;
    const from = key.startsWith("payment.") ? row["payment.currency"] : base;
    const rawKey = aliasSource[key] ?? key;
    const majorAlias = key === "price" || key === "amount";
    if (!majorAlias && !amountField.test(rawKey)) return original;
    const raw = row[rawKey];
    if (!raw || (from !== "USD" && from !== "KHR")) return "";
    let amount = Number(raw) / (majorAlias || from === "KHR" ? 1 : 100);
    if (mask.currency && mask.currency !== from) {
      if (!(rate > 0) || !Number.isFinite(rate)) return "";
      amount = from === base ? amount * rate : amount / rate;
    }
    return Number.isFinite(amount)
      ? (amount < 0 ? "-" : "") +
          mask.prefix +
          number.format(Math.abs(amount)) +
          mask.suffix
      : "";
  };
}
