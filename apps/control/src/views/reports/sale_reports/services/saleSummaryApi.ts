import type {
  SaleReport as SaleSummaryReport,
  SaleReportQuery as SaleSummaryQuery,
  SaleReportKind,
} from "../../../../../../../shared/saleReports";
import type { SaleSummaryOptions } from "../../../../../../../shared/saleSummaryReport";

type Request = <T>(path: string, init?: RequestInit) => Promise<T>;

export function saleSummaryApi(
  request: Request,
  kind: SaleReportKind = "sale-summary",
) {
  const endpoint = "/api/admin/pos/reports/" + kind;
  return {
    options: (signal: AbortSignal) =>
      request<SaleSummaryOptions>(endpoint + "/options", { signal }),
    report: (query: SaleSummaryQuery, signal: AbortSignal) => {
      const params = new URLSearchParams();
      for (const [key, value] of Object.entries(query))
        if (value !== "" && value !== undefined) params.set(key, String(value));
      return request<SaleSummaryReport>(endpoint + "?" + params, { signal });
    },
  };
}
