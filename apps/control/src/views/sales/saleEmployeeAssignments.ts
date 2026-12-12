import {
  saleMinorAmount,
  type SaleFormLine,
  type SaleProduct,
} from "./saleForm";
import type { SupportedCurrency } from "../../utils/currency";

export function salePortionLabel(
  portion: SaleProduct["portions"][number],
  fallback = "Normal",
) {
  return (
    [portion.label, portion.label_en, portion.label_km, portion.label_zh]
      .find((value) => value?.trim())
      ?.trim() || fallback
  );
}
export function saleServiceDuration(product: SaleProduct, portionId: string) {
  const minutes = (value: number | null | undefined) =>
    Number.isSafeInteger(value) && Number(value) > 0 ? Number(value) : null;
  return (
    minutes(
      product.portions.find((portion) => portion.id === portionId)
        ?.duration_min,
    ) ?? minutes(product.service_duration_min)
  );
}
export function validSaleAssignments(
  line: SaleFormLine,
  currency: SupportedCurrency,
  required = false,
) {
  const rows = line.commissions ?? [];
  if (required && !rows.length) return false;
  const keys = new Set<string>();
  return rows.every((row) => {
    const key = row.employeeId + "/" + row.rateType;
    const amount = saleMinorAmount(row.amount, currency);
    if (
      !row.employeeId ||
      keys.has(key) ||
      !["standard_rate", "ot_rate"].includes(row.rateType) ||
      row.amount === "" ||
      !Number.isSafeInteger(amount) ||
      amount < 0 ||
      (row.durationMin != null &&
        (!Number.isSafeInteger(row.durationMin) || row.durationMin <= 0))
    )
      return false;
    keys.add(key);
    return true;
  });
}
