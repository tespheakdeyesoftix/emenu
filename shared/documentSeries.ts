export const documentKinds = ["working_day", "cashier_shift", "sale"] as const;
export type DocumentKind = typeof documentKinds[number];
export type DocumentSeries = { pattern: string; digits: number };
export type BranchSeries = Record<DocumentKind, DocumentSeries>;

export const defaultBranchSeries: BranchSeries = {
  working_day: { pattern: "WD-{YYYY}-", digits: 4 },
  cashier_shift: { pattern: "SH-", digits: 4 },
  sale: { pattern: "INV-{YYYYMM}-", digits: 6 },
};

export function validSeries(value: unknown): value is DocumentSeries {
  if (!value || typeof value !== "object") return false;
  const { pattern, digits } = value as DocumentSeries;
  return typeof pattern === "string" && pattern.length <= 48 &&
    !/[{}\u0000-\u001f\u007f]/u.test(pattern.replace(/\{YYYY(?:MM)?\}/, "")) &&
    Number.isInteger(digits) && digits >= 1 && digits <= 12;
}

export function seriesPreview(series: DocumentSeries, date: string, sequence = 1) {
  return series.pattern.replace("{YYYYMM}", date.slice(0, 7).replace("-", ""))
    .replace("{YYYY}", date.slice(0, 4)) + String(sequence).padStart(series.digits, "0");
}
