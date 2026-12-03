import type {
  PivotQuery,
  PivotReport,
} from "../../../../../../../shared/saleAnalytics";
import type { SaleSummaryOptions } from "../../../../../../../shared/saleSummaryReport";
export function saleAnalyticsApi(
  request: <T>(path: string, init?: RequestInit) => Promise<T>,
) {
  const path = "/api/admin/pos/reports/sale-analytics";
  return {
    options: (signal: AbortSignal) =>
      request<SaleSummaryOptions>(path + "/options", { signal }),
    query: (query: PivotQuery, signal: AbortSignal) =>
      request<PivotReport>(path + "/query", {
        method: "POST",
        body: JSON.stringify(query),
        signal,
      }),
  };
}
