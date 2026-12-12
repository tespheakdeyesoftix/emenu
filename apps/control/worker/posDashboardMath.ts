import type { DashboardCurrency, DashboardSummary, DashboardTax } from "../../../shared/posDashboard";
import type { PosTaxRule } from "../../../shared/posProfile";

// Keep conversions in integer minor units, including reciprocal rates and signed reversals.
function decimalRatio(value: string): [bigint, bigint] | null {
  const match = /^(\d+)(?:\.(\d*))?(?:e([+-]?\d+))?$/i.exec(value.trim());
  if (!match || value.length > 80) return null;
  const power = Number(match[3] || 0) - (match[2]?.length || 0);
  // POS snapshots accept 80 characters: a 0.x quote can have 78 decimal places.
  // Preserve the existing positive-exponent bound while accepting long reciprocals.
  if (power > 18 || power < -78) return null;
  const digits = BigInt(match[1] + (match[2] || ""));
  if (digits <= 0n) return null;
  return power >= 0 ? [digits * 10n ** BigInt(power), 1n] : [digits, 10n ** BigInt(-power)];
}
export function roundRatio(numerator: bigint, denominator: bigint): number {
  if (denominator <= 0n) throw new Error("Invalid money denominator");
  const sign = numerator < 0n ? -1n : 1n;
  const absolute = numerator * sign;
  const value = Number(sign * ((2n * absolute + denominator) / (2n * denominator)));
  if (!Number.isSafeInteger(value)) throw new Error("The reporting amount exceeds the safe monetary limit");
  return value;
}
export function convertDashboardMoney(amount: number, source: DashboardCurrency, target: DashboardCurrency,
  saleCurrency: DashboardCurrency, savedRate: string): number | null {
  if (!Number.isSafeInteger(amount)) throw new Error("Invalid monetary amount");
  if (source === target) return amount;
  const rate = decimalRatio(savedRate);
  if (!rate) return null;
  const [n, d] = source === saleCurrency ? rate : [rate[1], rate[0]];
  const sourceUnits = source === "USD" ? 100n : 1n;
  const targetUnits = target === "USD" ? 100n : 1n;
  return roundRatio(BigInt(amount) * n * targetUnits, d * sourceUnits);
}
export type DashboardLine = {
  id: string; sale_id: string; line_number: number; product_id: string; product_name: string;
  portion_id: string | null; portion_name: string | null; category_id: string | null; category_name: string | null;
  revenue_group: string | null; quantity: number; subtotal_minor: number; discount_minor: number;
  allow_discount: number; discount_bps: number | null;
};
// Mirrors billDiscountBase. Allocate cumulatively, so the last eligible line receives the remainder.
export function allocateDashboardNet(
  lines: Pick<DashboardLine, "subtotal_minor" | "discount_minor" | "allow_discount" | "discount_bps">[],
  saleDiscount: number,
): number[] {
  const lineDiscount = lines.reduce((sum, line) => sum + line.discount_minor, 0);
  const billDiscount = saleDiscount - lineDiscount;
  const weights = lines.map(line => line.allow_discount === 1 && line.discount_minor === 0 && line.discount_bps == null
    ? Math.abs(line.subtotal_minor) : 0);
  const weight = weights.reduce((sum, value) => sum + value, 0);
  let through = 0, allocated = 0;
  const amounts = lines.map((line, index) => {
    through += weights[index];
    const cumulative = weight ? roundRatio(BigInt(billDiscount) * BigInt(through), BigInt(weight)) : 0;
    const share = cumulative - allocated;
    allocated = cumulative;
    return line.subtotal_minor - line.discount_minor - share;
  });
  // Legacy/split documents can contain a header adjustment that no saved line can explain.
  // The caller reports this difference as an explicit unallocated adjustment, never invents a product sale.
  return amounts;
}
export function convertDashboardLines(amounts: number[], convert: (amount: number) => number | null): number[] | null {
  let through = 0, allocated = 0;
  const result: number[] = [];
  for (const amount of amounts) {
    through += amount;
    const converted = convert(through);
    if (converted === null) return null;
    result.push(converted - allocated);
    allocated = converted;
  }
  return result;
}
export function emptyDashboardSummary(): DashboardSummary {
  return { gross_minor: 0, discounts_minor: 0, refunds_minor: 0, net_minor: 0, tax_minor: 0,
    tips_minor: 0, currency_rounding_minor: 0, rounding_minor: 0, collected_minor: 0, completed_count: 0, refund_count: 0,
    guests: 0, covered_bills: 0, average_minor: 0, conversion_rounding_minor: 0 };
}

export type DashboardTaxSource = { tax_minor: number; tax_1_amount: number; tax_2_amount: number; tax_3_amount: number;
  tax_rule_json: string | null; tax_rate_bps: number };
// Use the historical bill amounts and rule; never recompute taxes from today's settings.
export function dashboardTaxes(row: DashboardTaxSource, convert: (amount: number) => number | null): DashboardTax[] {
  let rule: Partial<PosTaxRule> | null = null;
  try { rule = JSON.parse(row.tax_rule_json || 'null'); } catch { /* Legacy metadata may be unavailable. */ }
  const native = [row.tax_1_amount, row.tax_2_amount, row.tax_3_amount];
  const residual = row.tax_minor - native.reduce((sum, value) => sum + value, 0);
  const amounts = convertDashboardLines([...native, residual], convert);
  if (!amounts) return [];
  const result: DashboardTax[] = [];
  for (const [index, slot] of ([1, 2, 3] as const).entries()) {
    if (!native[index]) continue;
    const name = rule?.[`tax_${slot}_name`];
    const rate = rule?.[`tax_${slot}_rate`] ?? (slot === 1 && row.tax_rate_bps > 0 ? row.tax_rate_bps / 100 : null);
    result.push({ name: typeof name === 'string' ? name : '', rate: typeof rate === 'number' && Number.isFinite(rate) ? rate : null, slot, amount_minor: amounts[index] });
  }
  if (residual) result.push({ name: '', rate: null, slot: null, amount_minor: amounts[3] });
  return result;
}
