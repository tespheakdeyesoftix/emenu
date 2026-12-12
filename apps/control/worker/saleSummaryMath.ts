import { emptySaleSummaryChartDay } from "../../../shared/saleSummaryReport";
import type {
  SaleSummaryChartDay,
  SaleSummaryGroup,
  SaleSummaryMetrics,
  SaleSummaryRow,
  SaleSummarySort,
  SaleSummaryTotals,
} from "../../../shared/saleSummaryReport";
import {
  allocateDashboardNet,
  convertDashboardLines,
  convertDashboardMoney,
  roundRatio,
  type DashboardLine,
} from "./posDashboardMath";
import { lineGross, saleLineTotals } from "./posApiCatalog";
import type { PosTaxRule } from "../../../shared/posProfile";

export type SummaryLine = DashboardLine & {
  unit_price_minor: number;
  tax_minor: number;
};
export type SummaryFact = {
  line: SummaryLine | null;
  metrics: SaleSummaryMetrics;
};

export type SummarySale = {
  id: string;
  business_date: string;
  currency: "USD" | "KHR";
  secondary_exchange_rate: string;
  subtotal_minor: number;
  discount_minor: number;
  guest_cover: number | null;
  tax_minor: number;
  total_minor: number;
  tax_mode: string;
  tax_rate_bps: number;
  tax_rule_json: string | null;
  reverses_sale_id: string | null;
  profile_id: string;
  profile_name: string;
  sale_type: string | null;
  sale_type_name: string | null;
  table_id: string | null;
  table_name: string | null;
  table_group_id: string | null;
  table_group_name: string | null;
  settled_by?: string | null;
  cashier_name?: string | null;
  customer_id?: string | null;
  customer_name?: string | null;
  delivery_company?: string | null;
  delivery_company_name?: string | null;
};
export const emptyMetrics = (): SaleSummaryMetrics => ({
  bills: 0,
  quantity: 0,
  guest_cover: 0,
  tax_minor: 0,
  total_minor: 0,
  gross_minor: 0,
  discount_minor: 0,
  net_minor: 0,
  average_minor: 0,
});

export function saleSummaryLineAmounts(
  sale: Pick<
    SummarySale,
    "tax_rule_json" | "tax_mode" | "tax_rate_bps" | "tax_minor" | "total_minor"
  >,
  lines: Pick<
    SummaryLine,
    | "subtotal_minor"
    | "discount_minor"
    | "tax_minor"
    | "quantity"
    | "unit_price_minor"
  >[],
  nativeNet: number[],
) {
  const rule: PosTaxRule | null = JSON.parse(sale.tax_rule_json || "null");
  const taxes = lines.map((line, index) => {
    const discount = line.subtotal_minor - nativeNet[index];
    if (discount === line.discount_minor) return line.tax_minor;
    const sign = line.quantity < 0 ? -1 : 1;
    return (
      sign *
      saleLineTotals(
        lineGross(line.unit_price_minor, Math.abs(line.quantity)),
        sale.tax_mode,
        sale.tax_rate_bps,
        rule,
        Math.abs(discount),
      ).tax_minor
    );
  });
  // Preserve saved header tax/rounding. Legacy residuals are shared by item net value.
  const reconcile = (amounts: number[], total: number) => {
    const remainder = total - amounts.reduce((sum, amount) => sum + amount, 0);
    let weights = nativeNet.map(Math.abs);
    if (!weights.some(Boolean))
      weights = lines.map((line) => Math.abs(line.subtotal_minor));
    if (!weights.some(Boolean)) weights = lines.map(() => 1);
    const weight = weights.reduce((sum, value) => sum + value, 0);
    let through = 0,
      allocated = 0;
    return amounts.map((amount, index) => {
      through += weights[index];
      const cumulative = roundRatio(
        BigInt(remainder) * BigInt(through),
        BigInt(weight),
      );
      const result = amount + cumulative - allocated;
      allocated = cumulative;
      return result;
    });
  };
  const taxLines = reconcile(taxes, sale.tax_minor);
  const totalLines = reconcile(
    nativeNet.map((value, index) => value + taxLines[index]),
    sale.total_minor,
  );
  return { taxLines, totalLines };
}

// Integer amounts and cumulative allocation keep every grouping reconciled to the bill.
export function createSummaryAccumulator(
  group: SaleSummaryGroup,
  currency: "USD" | "KHR",
  revenueGroups: { id: string; name: string }[] = [],
  revenueGroup = "",
  onFacts?: (
    sale: SummarySale,
    facts: SummaryFact[],
    bills: number,
    guestCover: number,
  ) => void,
) {
  const summary: SaleSummaryTotals = {
    ...emptyMetrics(),
    guest_cover: 0,
    tax_minor: 0,
    total_minor: 0,
  };
  const rows = new Map<string, SaleSummaryRow>();
  const days = new Map<string, SaleSummaryChartDay>();
  function add(
    target: Omit<SaleSummaryMetrics, "average_minor">,
    gross: number,
    net: number,
    quantity: number,
    bills: number,
    guestCover = 0,
    tax = 0,
    total = 0,
  ) {
    target.gross_minor += gross;
    target.net_minor += net;
    target.discount_minor += gross - net;
    target.quantity = Math.round((target.quantity + quantity) * 1000) / 1000;
    target.bills += bills;
    target.guest_cover += guestCover;
    target.tax_minor += tax;
    target.total_minor += total;
    for (const key of [
      "gross_minor",
      "net_minor",
      "discount_minor",
      "bills",
      "guest_cover",
      "tax_minor",
      "total_minor",
    ] as const)
      if (!Number.isSafeInteger(target[key]))
        throw new Error(
          "Report exceeds the safe monetary limit. Choose a smaller period.",
        );
  }
  function row(id: string, label: string) {
    if (!rows.has(id)) rows.set(id, { id, label, ...emptyMetrics() });
    return rows.get(id)!;
  }
  function accept(sale: SummarySale, lines: SummaryLine[]) {
    const included = lines.map(
      (line) => !revenueGroup || line.revenue_group === revenueGroup,
    );
    if (revenueGroup && !included.some(Boolean)) return;
    const convert = (value: number) => {
      const converted = convertDashboardMoney(
        value,
        sale.currency,
        currency,
        sale.currency,
        sale.secondary_exchange_rate,
      );
      if (converted === null)
        throw new Error(
          "A sale has no valid saved exchange rate. The report cannot be calculated.",
        );
      return converted;
    };
    // Allocate bill discounts and conversion rounding before selecting a revenue group.
    const nativeNet = allocateDashboardNet(lines, sale.discount_minor);
    const grossLines = convertDashboardLines(
      lines.map((line) => line.subtotal_minor),
      convert,
    )!;
    const netLines = convertDashboardLines(nativeNet, convert)!;
    const selectedSum = (values: number[]) =>
      values.reduce(
        (sum, value, index) => sum + (included[index] ? value : 0),
        0,
      );
    const gross = revenueGroup
        ? selectedSum(grossLines)
        : convert(sale.subtotal_minor),
      net = revenueGroup
        ? selectedSum(netLines)
        : convert(sale.subtotal_minor - sale.discount_minor);
    const bills = sale.reverses_sale_id ? 0 : 1;
    const guestCover = bills ? (sale.guest_cover ?? 0) : 0;
    const quantity = selectedSum(lines.map((line) => line.quantity));
    add(summary, gross, net, quantity, bills);
    // Count guest covers once per paid bill; a reversal copies the original cover count.
    summary.guest_cover += guestCover;
    let convertedTaxLines: number[] = [];
    let convertedTotalLines: number[] = [];
    let filteredTax = 0;
    let filteredTotal = 0;
    if (lines.length) {
      const { taxLines, totalLines } = saleSummaryLineAmounts(
        sale,
        lines,
        nativeNet,
      );
      convertedTaxLines = convertDashboardLines(taxLines, convert)!;
      filteredTax = selectedSum(convertedTaxLines);
      convertedTotalLines = convertDashboardLines(totalLines, convert)!;
      filteredTotal = selectedSum(convertedTotalLines);
      if (revenueGroup) {
        summary.tax_minor += filteredTax;
        summary.total_minor += filteredTotal;
      }
    }
    if (!revenueGroup) {
      summary.tax_minor += convert(sale.tax_minor);
      summary.total_minor += convert(sale.total_minor);
    }
    for (const key of ["guest_cover", "tax_minor", "total_minor"] as const)
      if (!Number.isSafeInteger(summary[key]))
        throw new Error(
          "Report exceeds the safe monetary limit. Choose a smaller period.",
        );
    const day =
      days.get(sale.business_date) ||
      emptySaleSummaryChartDay(sale.business_date);
    add(
      day,
      gross,
      net,
      quantity,
      bills,
      guestCover,
      revenueGroup ? filteredTax : convert(sale.tax_minor),
      revenueGroup ? filteredTotal : convert(sale.total_minor),
    );
    days.set(day.date, day);
    if (onFacts) {
      const facts: SummaryFact[] = [];
      lines.forEach((line, index) => {
        if (!included[index]) return;
        facts.push({
          line,
          metrics: {
            ...emptyMetrics(),
            quantity: line.quantity,
            gross_minor: grossLines[index],
            net_minor: netLines[index],
            discount_minor: grossLines[index] - netLines[index],
            tax_minor: convertedTaxLines[index],
            total_minor: convertedTotalLines[index],
          },
        });
      });
      const residual = {
        ...emptyMetrics(),
        gross_minor: gross - selectedSum(grossLines),
        net_minor: net - selectedSum(netLines),
        tax_minor: revenueGroup ? 0 : convert(sale.tax_minor) - filteredTax,
        total_minor: revenueGroup
          ? 0
          : convert(sale.total_minor) - filteredTotal,
      };
      residual.discount_minor = residual.gross_minor - residual.net_minor;
      if (
        !revenueGroup &&
        (!lines.length ||
          [
            residual.gross_minor,
            residual.net_minor,
            residual.tax_minor,
            residual.total_minor,
          ].some(Boolean))
      )
        facts.push({ line: null, metrics: residual });
      onFacts(sale, facts, bills, guestCover);
    }
    if (
      group === "product" ||
      group === "category" ||
      group === "revenue_group"
    ) {
      const counted = new Set<string>();
      lines.forEach((line, index) => {
        if (!included[index]) return;
        const id =
          group === "category"
            ? line.category_id || "__unknown"
            : group === "revenue_group"
              ? line.revenue_group || "__unknown"
              : line.product_id;
        const label =
          group === "category"
            ? line.category_name || ""
            : group === "revenue_group"
              ? revenueGroups.find((item) => item.id === line.revenue_group)
                  ?.name ||
                line.revenue_group ||
                ""
              : line.product_name;
        add(
          row(id, label),
          grossLines[index],
          netLines[index],
          line.quantity,
          counted.has(id) ? 0 : bills,
          counted.has(id) ? 0 : guestCover,
          convertedTaxLines[index],
          convertedTotalLines[index],
        );
        counted.add(id);
      });
      const grossRemainder = gross - selectedSum(grossLines);
      const netRemainder = net - selectedSum(netLines);
      const taxRemainder = revenueGroup
        ? 0
        : convert(sale.tax_minor) - filteredTax;
      const totalRemainder = revenueGroup
        ? 0
        : convert(sale.total_minor) - filteredTotal;
      if (
        grossRemainder ||
        netRemainder ||
        taxRemainder ||
        totalRemainder ||
        !lines.length
      )
        add(
          row("__adjustment", ""),
          grossRemainder,
          netRemainder,
          0,
          bills,
          lines.length ? 0 : guestCover,
          taxRemainder,
          totalRemainder,
        );
    } else {
      const dimension: Record<
        Exclude<SaleSummaryGroup, "product" | "category" | "revenue_group">,
        [string, string]
      > = {
        date: [sale.business_date, sale.business_date],
        month: [sale.business_date.slice(0, 7), sale.business_date.slice(0, 7)],
        year: [sale.business_date.slice(0, 4), sale.business_date.slice(0, 4)],
        pos_profile: [sale.profile_id, sale.profile_name],
        cashier: [
          sale.settled_by || "__unknown",
          sale.cashier_name || sale.settled_by || "",
        ],
        customer: [
          sale.customer_id || "__walk_in",
          sale.customer_id ? sale.customer_name || sale.customer_id : "",
        ],
        delivery_company: [
          sale.delivery_company || "__unknown",
          sale.delivery_company_name || sale.delivery_company || "",
        ],
        sale_type: [
          sale.sale_type || "__unknown",
          sale.sale_type_name || sale.sale_type || "",
        ],
        table: [sale.table_id || "__unknown", sale.table_name || ""],
        table_group: [
          sale.table_group_id || "__unknown",
          sale.table_group_name || "",
        ],
      };
      const [id, label] = dimension[group];
      add(
        row(id, label),
        gross,
        net,
        quantity,
        bills,
        guestCover,
        revenueGroup ? filteredTax : convert(sale.tax_minor),
        revenueGroup ? filteredTotal : convert(sale.total_minor),
      );
    }
  }
  function finish() {
    for (const metric of [summary, ...rows.values()])
      metric.average_minor = metric.bills
        ? roundRatio(BigInt(metric.net_minor), BigInt(metric.bills))
        : 0;
    return { summary, rows: [...rows.values()], days };
  }
  return { accept, finish };
}

export function sortSummaryRows(
  rows: SaleSummaryRow[],
  by: SaleSummarySort,
  direction: "asc" | "desc",
) {
  return rows.sort((a, b) => {
    const difference =
      by === "label" ? a.label.localeCompare(b.label) : a[by] - b[by];
    return (
      difference * (direction === "asc" ? 1 : -1) || a.id.localeCompare(b.id)
    );
  });
}
