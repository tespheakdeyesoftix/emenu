import type { BillDiscount } from "./posApiSales";
import { integer, invalid, object, optionalText } from "./posApiCore";

export function adminSaleDiscount(
  value: unknown,
  saved: BillDiscount | null,
): BillDiscount | null {
  if (value === undefined) return saved;
  if (value === null) return null;
  const input = object(value);
  const hasAmount = input.amount_minor != null;
  if (hasAmount === (input.percent_bps != null))
    invalid("Choose a bill discount amount or percentage");
  const note = optionalText(input.note, "bill discount note", 500) ?? "";
  return hasAmount
    ? {
        amount_minor: integer(input.amount_minor, "bill discount amount", 1),
        note,
      }
    : {
        percent_bps: integer(
          input.percent_bps,
          "bill discount percentage",
          1,
          10000,
        ),
        note,
      };
}
