export const seriesTables = [
  "working_days",
  "cashier_shifts",
  "sales",
  "orders",
  "products",
] as const;
export type SeriesTable = (typeof seriesTables)[number];
export const seriesResets = [
  "yearly",
  "monthly",
  "daily",
  "continues",
] as const;
export type SeriesReset = (typeof seriesResets)[number];
export const seriesConfigFields = {
  working_day: "working_day_series_id",
  cashier_shift: "cashier_shift_series_id",
  sale: "sale_series_id",
} as const;
export const seriesTableByKind = {
  working_day: "working_days",
  cashier_shift: "cashier_shifts",
  sale: "sales",
} as const;
export type ManagedDocumentSeries = {
  id: string;
  business_id: string;
  name: string;
  table_name: SeriesTable;
  template: string;
  reset: SeriesReset;
  digits: number;
  current: number;
  current_period: string;
  revision: number;
  counter_epoch: number;
  next_number?: string;
  minimum_current?: number;
  previous_highest?: number;
  allow_duplicate_numbers?: boolean;
  assigned_profiles?: number;
  assigned_categories?: number;
};
export function seriesPeriod(reset: SeriesReset, date: string) {
  return reset === "continues"
    ? ""
    : date
        .replaceAll("-", "")
        .slice(0, reset === "yearly" ? 4 : reset === "monthly" ? 6 : 8);
}
export function renderSeriesTemplate(template: string, date: string) {
  const tokens: Record<string, string> = {
    YYYY: date.slice(0, 4),
    MM: date.slice(5, 7),
    DD: date.slice(8, 10),
    YYYYMM: date.slice(0, 7).replaceAll("-", ""),
    YYYYMMDD: date.replaceAll("-", ""),
  };
  return template.replace(
    /\{(YYYYMMDD|YYYYMM|YYYY|MM|DD)\}/g,
    (_, token) => tokens[token],
  );
}
export function validSeriesTemplate(template: string) {
  if (
    !template.trim() ||
    template.length > 80 ||
    /[{}\u0000-\u001f\u007f]/u.test(
      template.replace(/\{(YYYYMMDD|YYYYMM|YYYY|MM|DD)\}/g, ""),
    )
  )
    return false;
  // Reset periods and prefix formatting are independent. Reuse is controlled
  // by the explicit manual-reset state, not by the template syntax.
  return true;
}
export function managedSeriesPreview(
  series: Pick<ManagedDocumentSeries, "template" | "digits">,
  date: string,
  next = 1,
) {
  return (
    renderSeriesTemplate(series.template, date) +
    String(next).padStart(series.digits, "0")
  );
}
