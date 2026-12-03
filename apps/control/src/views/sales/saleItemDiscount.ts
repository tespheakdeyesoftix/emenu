import type { SaleFormLine } from "./saleForm";

export function changeSaleDiscountAmount(
  line: SaleFormLine,
  value: string | number,
) {
  line.discountMode = "amount";
  line.discount = value;
  line.discountPercent = 0;
  line.discountBps = null;
  if (Number(value) === 0) line.discountNote = "";
}

export function changeSaleDiscountPercent(
  line: SaleFormLine,
  value: string | number,
) {
  line.discountMode = "percent";
  line.discountPercent = value;
  line.discount = 0;
  const percent = Number(value);
  // Preserve incomplete input in the row, and prevent a quote until it is valid.
  line.discountBps =
    value === "" || !Number.isFinite(percent)
      ? -1
      : percent === 0
        ? null
        : Math.round(percent * 100);
  if (value !== "" && percent === 0) line.discountNote = "";
}

export function setSaleDiscountMode(line: SaleFormLine, value: string) {
  if (value !== "amount" && value !== "percent") return;
  line.discountMode = value;
  line.discount = 0;
  line.discountPercent = 0;
  line.discountBps = null;
  line.discountNote = "";
}
