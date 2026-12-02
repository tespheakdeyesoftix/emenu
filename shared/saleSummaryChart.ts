import type { SaleSummaryReport } from "./saleSummaryReport";

const DAY = 86_400_000;
export const saleSummaryChartMetrics = [
  "bills",
  "quantity",
  "guest_cover",
  "gross_minor",
  "discount_minor",
  "net_minor",
  "tax_minor",
  "total_minor",
] as const;
export type SaleSummaryChartMetric = (typeof saleSummaryChartMetrics)[number];
export type SaleSummaryChartInterval = "date" | "week" | "month" | "year";
export type SaleSummaryChartType = "line" | "bar" | "area";
export type SaleSummaryChartRow = {
  label: string;
  period: string;
  value: number;
} & Partial<Record<SaleSummaryChartMetric, number>>;

// Dates are saved business dates. UTC arithmetic avoids browser timezone/DST shifts.
export function summarizeSaleChart(
  days: SaleSummaryReport["chart"],
  from: string,
  to: string,
  metrics: readonly SaleSummaryChartMetric[] = [],
): { interval: SaleSummaryChartInterval; rows: SaleSummaryChartRow[] } {
  const start = Date.parse(from),
    end = Date.parse(to);
  const duration = (end - start) / DAY + 1;
  const interval: SaleSummaryChartInterval =
    duration <= 31
      ? "date"
      : duration <= 90
        ? "week"
        : duration <= 730
          ? "month"
          : "year";
  if (!Number.isFinite(duration) || duration < 1) return { interval, rows: [] };
  const keyFor = (date: string) => {
    if (interval === "year") return date.slice(0, 4);
    if (interval === "month") return date.slice(0, 7);
    if (interval === "date") return date;
    const instant = new Date(date);
    instant.setUTCDate(instant.getUTCDate() - ((instant.getUTCDay() + 6) % 7));
    return instant.toISOString().slice(0, 10);
  };
  const buckets = new Map<
    string,
    {
      from: string;
      to: string;
      value: number;
      metrics: Partial<Record<SaleSummaryChartMetric, number>>;
    }
  >();
  // Include empty periods and clip partial weeks/months/years to the selected range.
  for (let instant = start; instant <= end; instant += DAY) {
    const date = new Date(instant).toISOString().slice(0, 10);
    const key = keyFor(date);
    const bucket = buckets.get(key);
    if (bucket) bucket.to = date;
    else
      buckets.set(key, {
        from: date,
        to: date,
        value: 0,
        metrics: Object.fromEntries(metrics.map((metric) => [metric, 0])),
      });
  }
  for (const day of days) {
    if (day.date < from || day.date > to) continue;
    const bucket = buckets.get(keyFor(day.date));
    if (bucket) {
      bucket.value += day.net_minor;
      for (const metric of metrics) {
        const value = (bucket.metrics[metric] || 0) + (day[metric] || 0);
        bucket.metrics[metric] =
          metric === "quantity" ? Math.round(value * 1000) / 1000 : value;
      }
    }
  }
  return {
    interval,
    rows: [...buckets.entries()].map(([key, bucket]) => ({
      label: interval === "week" ? bucket.from : key,
      period:
        bucket.from === bucket.to
          ? bucket.from
          : `${bucket.from} — ${bucket.to}`,
      value: bucket.value,
      ...bucket.metrics,
    })),
  };
}
