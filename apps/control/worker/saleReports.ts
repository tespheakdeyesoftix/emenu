import {
  saleReportColumns,
  saleReportDefinitions,
  type SaleReportKind,
  type SaleReportRow,
} from "../../../shared/saleReports";
import {
  emptySaleSummaryChartDay,
  type SaleSummaryChartDay,
  type SaleSummaryGroup,
  type SaleSummaryMetrics,
} from "../../../shared/saleSummaryReport";
import {
  createSummaryAccumulator,
  emptyMetrics,
  type SummarySale,
  type SummaryLine,
} from "./saleSummaryMath";
import { convertDashboardMoney, roundRatio } from "./posDashboardMath";

export type ReportSale = SummarySale & {
  branch_id?: string;
  document_number: string | null;
  status: string;
  settled_at: string | null;
  business_date: string;
  branch_name: string;
  customer_name: string | null;
  cashier_name: string | null;
  reason: string | null;
  currency_rounding_minor?: number;
  merged_into_bill_id?: string | null;
  destination_bill?: string | null;
};
export type ReportLine = SummaryLine & {
  status: string;
  void_reason: string | null;
  total_minor: number;
};
export type ReportPayment = {
  sale_id: string;
  payment_type_id: string;
  payment_type_name: string;
  currency: "USD" | "KHR";
  entry_type: string;
  amount_minor: number;
};

export function sortSaleReportRows(
  rows: SaleReportRow[],
  key: string,
  direction: "asc" | "desc",
) {
  return rows.sort((a, b) => {
    const left = a[key],
      right = b[key];
    const difference =
      typeof left === "number" && typeof right === "number"
        ? left - right
        : String(left ?? "").localeCompare(String(right ?? ""));
    return (
      difference * (direction === "asc" ? 1 : -1) || a.id.localeCompare(b.id)
    );
  });
}
function add(
  target: SaleSummaryMetrics | SaleSummaryChartDay,
  value: SaleSummaryMetrics,
) {
  for (const key of [
    "bills",
    "quantity",
    "guest_cover",
    "gross_minor",
    "discount_minor",
    "net_minor",
    "tax_minor",
    "total_minor",
  ] as const) {
    target[key] += value[key];
    if (key === "quantity") target[key] = Math.round(target[key] * 1000) / 1000;
    else if (!Number.isSafeInteger(target[key]))
      throw Error(
        "Report exceeds the safe numeric limit. Narrow your filters.",
      );
  }
}

// All endpoints use the same saved-price, discount-allocation and FX calculation.
export function createSaleReportAccumulator(
  kind: SaleReportKind,
  group: string,
  currency: "USD" | "KHR",
  timezone: string,
  revenueGroups: { id: string; name: string }[],
  revenueGroup: string,
  paymentType: string,
  view = "",
) {
  const base = createSummaryAccumulator(
    (kind === "sale-summary" || kind === "top-sale"
      ? group
      : "date") as SaleSummaryGroup,
    currency,
    revenueGroups,
    revenueGroup,
  );
  const summary = { ...emptyMetrics(), rounding_minor: 0 },
    rows = new Map<string, SaleReportRow>(),
    days = new Map<string, SaleSummaryChartDay>();
  if (kind === "hourly-sale-summary")
    for (let hour = 0; hour < 24; hour++) {
      const label = String(hour).padStart(2, "0") + ":00";
      rows.set(label, { ...emptyMetrics(), id: label, label });
    }
  const calculate = (
    sale: SummarySale,
    lines: SummaryLine[],
    filter = revenueGroup,
  ) => {
    const accumulator = createSummaryAccumulator(
      "date",
      currency,
      revenueGroups,
      filter,
    );
    accumulator.accept(sale, lines);
    return accumulator.finish().summary;
  };
  const addDay = (date: string, value: SaleSummaryMetrics) => {
    const day = days.get(date) || emptySaleSummaryChartDay(date);
    add(day, value);
    days.set(date, day);
  };
  const details = (sale: ReportSale) => ({
    business_date: sale.business_date,
    closed_at: sale.settled_at,
    branch_name: sale.branch_name,
    profile_name: sale.profile_name,
    customer_name: sale.customer_name || "",
    sale_type_name: sale.sale_type_name || sale.sale_type || "",
    cashier_name: sale.cashier_name || "",
  });
  function accept(
    sale: ReportSale,
    allLines: ReportLine[],
    payments: ReportPayment[],
  ) {
    const lines = allLines.filter((line) => line.status !== "void");
    if (kind === "sale-summary" || kind === "top-sale") {
      base.accept(sale, lines);
      return;
    }
    const metric = calculate(sale, lines);
    if (kind === "sale-transaction") {
      rows.set(sale.id, {
        ...metric,
        ...details(sale),
        id: sale.id,
        label: sale.document_number || sale.id,
      });
      add(summary, metric);
      addDay(sale.business_date, metric);
      return;
    }
    if (kind === "hourly-sale-summary") {
      const stamp = sale.settled_at
        ? new Date(
            /(?:Z|[+-]\d{2}:?\d{2})$/i.test(sale.settled_at)
              ? sale.settled_at
              : sale.settled_at.replace(" ", "T") + "Z",
          )
        : null;
      const hour =
        stamp && Number.isFinite(stamp.getTime())
          ? new Intl.DateTimeFormat("en-GB", {
              timeZone: timezone,
              hour: "2-digit",
              hourCycle: "h23",
            }).format(stamp) + ":00"
          : "Unknown";
      const row = rows.get(hour) || {
        ...emptyMetrics(),
        id: hour,
        label: hour,
      };
      add(row, metric);
      rows.set(hour, row);
      add(summary, metric);
      addDay(sale.business_date, metric);
      return;
    }
    if (kind === "payment-type-breakdown") {
      // Revenue groups are item-based; allocate each tender proportionally to matching items.
      const full = revenueGroup ? calculate(sale, lines, "") : metric;
      if (revenueGroup && !full.total_minor && metric.total_minor)
        throw Error("Cannot allocate payments for a bill with a zero total.");
      const counted = new Set<string>();
      const billMetric = emptyMetrics();
      const cumulative = new Map<
        string,
        { native: number; allocated: number; nativeAllocated: number }
      >();
      for (const payment of payments) {
        if (paymentType && payment.payment_type_id !== paymentType) continue;
        const through = cumulative.get(payment.currency) || {
          native: 0,
          allocated: 0,
          nativeAllocated: 0,
        };
        through.native += payment.amount_minor;
        const converted = convertDashboardMoney(
          through.native,
          payment.currency,
          currency,
          sale.currency,
          sale.secondary_exchange_rate,
        );
        if (converted === null)
          throw Error("A payment has no valid saved exchange rate.");
        const allocated = revenueGroup
          ? full.total_minor
            ? roundRatio(
                BigInt(converted) *
                  BigInt(metric.total_minor) *
                  (full.total_minor < 0 ? -1n : 1n),
                BigInt(Math.abs(full.total_minor)),
              )
            : 0
          : converted;
        const amount = allocated - through.allocated;
        const nativeAllocated = revenueGroup
          ? full.total_minor
            ? roundRatio(
                BigInt(through.native) *
                  BigInt(metric.total_minor) *
                  (full.total_minor < 0 ? -1n : 1n),
                BigInt(Math.abs(full.total_minor)),
              )
            : 0
          : through.native;
        const nativeAmount = nativeAllocated - through.nativeAllocated;
        cumulative.set(payment.currency, {
          native: through.native,
          allocated,
          nativeAllocated,
        });
        const value = emptyMetrics();
        value.quantity = payment.entry_type === "change" ? 0 : 1;
        if (payment.entry_type === "reversal" && amount < 0)
          value.discount_minor = -amount;
        else value.gross_minor = amount;
        value.total_minor = value.net_minor = amount;
        const id =
          group === "currency" ? payment.currency : payment.payment_type_id;
        const row = rows.get(id) || {
          ...emptyMetrics(),
          id,
          label:
            group === "currency" ? payment.currency : payment.payment_type_name,
          ...(group === "currency"
            ? {
                currency: payment.currency,
                tendered_minor: 0,
                change_minor: 0,
                refund_minor: 0,
                native_net_minor: 0,
              }
            : {}),
        };
        if (group === "currency") {
          const key =
            payment.entry_type === "change"
              ? "change_minor"
              : payment.entry_type === "reversal"
                ? "refund_minor"
                : "tendered_minor";
          row[key] =
            Number(row[key]) +
            (key === "tendered_minor" ? nativeAmount : -nativeAmount);
          row.native_net_minor = Number(row.native_net_minor) + nativeAmount;
          if (![row[key], row.native_net_minor].every(Number.isSafeInteger))
            throw Error("Payment amounts exceed the safe monetary limit.");
        }
        add(row, value);
        add(billMetric, value);
        if (
          !sale.reverses_sale_id &&
          payment.entry_type !== "change" &&
          !counted.has(row.id)
        ) {
          row.bills++;
          counted.add(row.id);
        }
        rows.set(row.id, row);
      }
      billMetric.bills = counted.size ? 1 : 0;
      if (
        payments.some(
          (payment) => !paymentType || payment.payment_type_id === paymentType,
        )
      ) {
        const rounding = convertDashboardMoney(
          sale.currency_rounding_minor || 0,
          sale.currency,
          currency,
          sale.currency,
          sale.secondary_exchange_rate,
        );
        if (rounding === null)
          throw Error("A bill has no valid saved exchange rate.");
        summary.rounding_minor += rounding;
        if (!Number.isSafeInteger(summary.rounding_minor))
          throw Error("Bill rounding exceeds the safe monetary limit.");
      }
      add(summary, billMetric);
      addDay(sale.business_date, billMetric);
      return;
    }
    if (view === "operations") {
      if (
        sale.status === "cancelled" &&
        sale.merged_into_bill_id &&
        (!revenueGroup ||
          lines.some((line) => line.revenue_group === revenueGroup))
      ) {
        rows.set(sale.id + ":merge", {
          ...metric,
          ...details(sale),
          id: sale.id + ":merge",
          label: sale.document_number || sale.id,
          event_type: "merged_bill",
          destination_bill: sale.destination_bill || sale.merged_into_bill_id,
        });
        add(summary, metric);
        addDay(sale.business_date, metric);
      }
      return;
    }
    // Cancelled bill values exclude already-voided lines. Void lines are separate events.
    let countedBill = false;
    const event = (
      id: string,
      value: SaleSummaryMetrics,
      type: string,
      product: string,
      reason: string,
    ) => {
      rows.set(id, {
        ...value,
        ...details(sale),
        id,
        label: sale.document_number || sale.id,
        event_type: type,
        product_name: product,
        reason,
      });
      const unique = {
        ...value,
        bills: countedBill ? 0 : 1,
        guest_cover: countedBill ? 0 : sale.guest_cover || 0,
      };
      countedBill = true;
      add(summary, unique);
      addDay(sale.business_date, unique);
    };
    if (
      sale.status === "cancelled" &&
      !sale.merged_into_bill_id &&
      (!revenueGroup ||
        lines.some((line) => line.revenue_group === revenueGroup))
    )
      event(
        sale.id + ":cancelled",
        metric,
        "cancelled_bill",
        "",
        sale.reason || "",
      );
    for (const line of allLines) {
      if (
        line.status !== "void" ||
        (revenueGroup && line.revenue_group !== revenueGroup)
      )
        continue;
      const value = calculate(
        {
          ...sale,
          subtotal_minor: line.subtotal_minor,
          discount_minor: line.discount_minor,
          tax_minor: line.tax_minor,
          total_minor: line.total_minor,
          guest_cover: 0,
          reverses_sale_id: null,
        },
        [line],
      );
      event(
        sale.id + ":" + line.id,
        value,
        "voided_item",
        line.product_name,
        line.void_reason || "",
      );
    }
  }
  function finish() {
    if (kind === "sale-summary" || kind === "top-sale") return base.finish();
    return { summary, rows: [...rows.values()], days };
  }
  return {
    accept,
    finish,
    columns: saleReportColumns(kind, group, view),
    group:
      kind === "sale-summary" || kind === "top-sale"
        ? group
        : kind === "payment-type-breakdown"
          ? group
          : view === "operations"
            ? "operations"
            : saleReportDefinitions[kind].group,
  };
}

// Ratios use the complete filtered grand total; cumulative order precedes paging/Top N.
export function addSaleContributions(
  rows: SaleReportRow[],
  grandTotal: number,
) {
  let cumulative = 0;
  return rows.map((row) => {
    cumulative += row.total_minor;
    if (!Number.isSafeInteger(cumulative))
      throw Error("Ranked sales exceed the safe monetary limit.");
    return {
      ...row,
      contribution: grandTotal > 0 ? row.total_minor / grandTotal : null,
      cumulative_contribution: grandTotal > 0 ? cumulative / grandTotal : null,
    };
  });
}
