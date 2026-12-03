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
export const topSaleViews = ["top", "low", "no_sales"] as const;
export const voidSaleViews = ["voids", "operations"] as const;
export type SaleReportView =
  (typeof topSaleViews)[number] | (typeof voidSaleViews)[number];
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
    groups: ["payment_type", "currency"],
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
  format: "text" | "number" | "money" | "date" | "datetime" | "percent";
  currency_key?: string;
  sortable: boolean;
};
export type SaleReport = Omit<
  SaleSummaryReport,
  "meta" | "columns" | "rows" | "sort" | "summary"
> & {
  meta: Omit<SaleSummaryReport["meta"], "group_by"> & {
    group_by: string;
    report_kind?: SaleReportKind;
    top_limit?: number;
    view?: SaleReportView;
  };
  columns: SaleReportColumn[];
  rows: SaleReportRow[];
  summary: SaleSummaryReport["summary"] & Record<string, number | null>;
  sort: { by: string; direction: "asc" | "desc" };
  chart_rows?: SaleSummaryChartRow[];
  chart_interval?: SaleReportChartInterval;
};
export type SaleReportQuery = Omit<SaleSummaryQuery, "group_by" | "sort_by"> & {
  group_by: string;
  sort_by: string;
  top_limit?: number;
  view?: SaleReportView;
};
export type SaleReportChartInterval =
  | SaleSummaryChartInterval
  | "hour"
  | "product"
  | "category"
  | "table"
  | "payment_type"
  | "currency";
export const saleReportMetricKeys = (kind: SaleReportKind, view?: string) =>
  kind === "void-sale" && view === "operations"
    ? ["bills", "quantity", "total_minor"]
    : kind === "payment-type-breakdown"
      ? ([
          "bills",
          "quantity",
          "gross_minor",
          "discount_minor",
          "total_minor",
          "rounding_minor",
        ] as const)
      : saleSummarySortKeys.filter((key) => key !== "label");
export const saleReportChartMetrics = (kind: SaleReportKind, view?: string) =>
  kind === "void-sale" && view === "operations"
    ? saleSummaryChartMetrics.filter((key) =>
        ["bills", "quantity", "total_minor"].includes(key),
      )
    : kind === "payment-type-breakdown"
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
export function saleReportColumns(
  kind: SaleReportKind,
  group = "",
  view = "",
): SaleReportColumn[] {
  if (kind === "payment-type-breakdown" && group === "currency")
    return [
      { key: "label", format: "text", sortable: true },
      ...["bills", "quantity"].map((key) => ({
        key,
        format: "number" as const,
        sortable: true,
      })),
      ...[
        "tendered_minor",
        "change_minor",
        "refund_minor",
        "native_net_minor",
      ].map((key) => ({
        key,
        format: "money" as const,
        currency_key: "currency",
        sortable: true,
      })),
      { key: "total_minor", format: "money", sortable: true },
    ];
  if (kind === "void-sale" && view === "operations")
    return [
      "label",
      "business_date",
      "event_type",
      "destination_bill",
      "branch_name",
      "profile_name",
      "quantity",
      "total_minor",
    ].map((key) => ({
      key,
      format:
        key === "business_date"
          ? "date"
          : key === "quantity"
            ? "number"
            : key === "total_minor"
              ? "money"
              : "text",
      sortable: true,
    }));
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
      (key) =>
        key !== "rounding_minor" &&
        (kind !== "sale-transaction" || key !== "bills"),
    ),
    ...(kind === "top-sale" ? ["contribution", "cumulative_contribution"] : []),
  ].map((key) => ({
    key,
    format:
      key === "contribution" || key === "cumulative_contribution"
        ? "percent"
        : key === "business_date"
          ? "date"
          : key === "closed_at"
            ? "datetime"
            : key.endsWith("_minor")
              ? "money"
              : (saleSummarySortKeys as readonly string[]).includes(key) &&
                  key !== "label"
                ? "number"
                : "text",
    sortable: key !== "cumulative_contribution",
  }));
}
