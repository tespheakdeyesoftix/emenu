import {
  saleSummaryGroups,
  saleSummarySortKeys,
  type SaleSummaryReport,
  type SaleSummaryRow,
  type SaleSummaryQuery,
} from "./saleSummaryReport";
import {
  saleSummaryChartMetrics,
  type SaleSummaryChartRow,
  type SaleSummaryChartInterval,
} from "./saleSummaryChart";

export const saleReportKinds = [
  "sale-summary",
  "sale-transaction",
  "hourly-sale-summary",
  "top-sale",
  "payment-type-breakdown",
  "void-sale",
] as const;
export type SaleReportKind = (typeof saleReportKinds)[number];
export const topSaleGroups = ["product", "category", "table"] as const;
export const topSaleLimits = [10, 20, 50, 100] as const;
export const saleReportDefinitions = {
  "sale-summary": {
    page: "saleSummaryReport",
    group: "category",
    groups: saleSummaryGroups,
    sort: "total_minor",
  },
  "sale-transaction": {
    page: "saleTransactionReport",
    group: "transaction",
    groups: ["transaction"],
    sort: "closed_at",
  },
  "hourly-sale-summary": {
    page: "hourlySaleSummary",
    group: "hour",
    groups: ["hour"],
    sort: "label",
  },
  "top-sale": {
    page: "topSaleReport",
    group: "product",
    groups: topSaleGroups,
    sort: "total_minor",
  },
  "payment-type-breakdown": {
    page: "paymentTypeBreakdown",
    group: "payment_type",
    groups: ["payment_type"],
    sort: "total_minor",
  },
  "void-sale": {
    page: "voidSaleReport",
    group: "void_event",
    groups: ["void_event"],
    sort: "business_date",
  },
} as const;
export type SaleReportRow = SaleSummaryRow &
  Record<string, string | number | null>;
export type SaleReportColumn = {
  key: string;
  format: "text" | "number" | "money" | "date" | "datetime";
  sortable: boolean;
};
export type SaleReport = Omit<
  SaleSummaryReport,
  "meta" | "columns" | "rows" | "sort"
> & {
  meta: Omit<SaleSummaryReport["meta"], "group_by"> & {
    group_by: string;
    report_kind?: SaleReportKind;
    top_limit?: number;
  };
  columns: SaleReportColumn[];
  rows: SaleReportRow[];
  sort: { by: string; direction: "asc" | "desc" };
  chart_rows?: SaleSummaryChartRow[];
  chart_interval?: SaleReportChartInterval;
};
export type SaleReportQuery = Omit<SaleSummaryQuery, "group_by" | "sort_by"> & {
  group_by: string;
  sort_by: string;
  top_limit?: number;
};
export type SaleReportChartInterval =
  | SaleSummaryChartInterval
  | "hour"
  | "product"
  | "category"
  | "table"
  | "payment_type";
export const saleReportMetricKeys = (kind: SaleReportKind) =>
  kind === "payment-type-breakdown"
    ? ([
        "bills",
        "quantity",
        "gross_minor",
        "discount_minor",
        "total_minor",
      ] as const)
    : saleSummarySortKeys.filter((key) => key !== "label");
export const saleReportChartMetrics = (kind: SaleReportKind) =>
  kind === "payment-type-breakdown"
    ? saleSummaryChartMetrics.filter((key) =>
        [
          "bills",
          "quantity",
          "gross_minor",
          "discount_minor",
          "net_minor",
          "total_minor",
        ].includes(key),
      )
    : [...saleSummaryChartMetrics];
export function saleReportColumns(kind: SaleReportKind): SaleReportColumn[] {
  const extra =
    kind === "sale-transaction"
      ? [
          "business_date",
          "closed_at",
          "branch_name",
          "profile_name",
          "customer_name",
          "sale_type_name",
          "cashier_name",
        ]
      : kind === "void-sale"
        ? [
            "business_date",
            "event_type",
            "product_name",
            "reason",
            "branch_name",
            "profile_name",
            "customer_name",
          ]
        : [];
  return [
    "label",
    ...extra,
    ...saleReportMetricKeys(kind).filter(
      (key) => kind !== "sale-transaction" || key !== "bills",
    ),
  ].map((key) => ({
    key,
    format:
      key === "business_date"
        ? "date"
        : key === "closed_at"
          ? "datetime"
          : key.endsWith("_minor")
            ? "money"
            : (saleSummarySortKeys as readonly string[]).includes(key) &&
                key !== "label"
              ? "number"
              : "text",
    sortable: true,
  }));
}
