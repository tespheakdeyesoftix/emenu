import type { QuoteLine } from "./bookingHost";

// USD amounts use cents. KHR line totals settle in whole riel, but quoted unit prices can have two decimals.
export const bookingMoneyFactor = (currency: string) =>
  currency === "KHR" ? 1 : 100;
const priceScale = (currency: string) => (currency === "KHR" ? 100 : 1);
const maxMinor = 100_000_000_000;

export function hasPrecision(value: number, scale: number) {
  return (
    Number.isFinite(value) &&
    Number.isSafeInteger(Math.round(value * scale)) &&
    Math.round(value * scale) / scale === value
  );
}
export const validQuoteQuantity = (value: number) =>
  value > 0 && value <= 999 && hasPrecision(value, 1000);
export const validQuotePrice = (value: number, currency: string) =>
  value >= 0 && value <= maxMinor && hasPrecision(value, priceScale(currency));

export function quoteUnitPrice(
  base: number,
  modifiers: NonNullable<QuoteLine["modifiers"]>,
  free: boolean,
  currency: string,
) {
  const scale = priceScale(currency);
  return free
    ? 0
    : (Math.round(base * scale) +
        modifiers.reduce((sum, m) => sum + m.price * scale, 0)) /
        scale;
}

export function quoteAmounts(
  line: Pick<
    QuoteLine,
    | "quantity"
    | "unitPrice"
    | "currency"
    | "discountMinor"
    | "discountBps"
    | "isFree"
  >,
) {
  if (
    !validQuoteQuantity(line.quantity) ||
    !validQuotePrice(line.unitPrice, line.currency)
  )
    return null;
  const scale = priceScale(line.currency);
  const units = BigInt(Math.round(line.unitPrice * scale));
  const quantity = BigInt(Math.round(line.quantity * 1000));
  const divisor = BigInt(scale * 1000);
  const gross = Number((units * quantity + divisor / 2n) / divisor);
  if (gross > maxMinor) return null;
  const fixed = line.discountMinor ?? 0,
    bps = line.discountBps ?? 0;
  if (
    !Number.isSafeInteger(fixed) ||
    fixed < 0 ||
    fixed > gross ||
    !Number.isSafeInteger(bps) ||
    bps < 0 ||
    bps > 10000 ||
    (fixed > 0 && bps > 0) ||
    (line.isFree && (fixed > 0 || bps > 0))
  )
    return null;
  const discount = bps ? Math.floor((gross * bps + 5000) / 10000) : fixed;
  return { gross, discount, total: gross - discount };
}

export function formatQuoteMoney(minor: number, currency: string) {
  return new Intl.NumberFormat(undefined, {
    style: "currency",
    currency,
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  }).format(minor / bookingMoneyFactor(currency));
}
