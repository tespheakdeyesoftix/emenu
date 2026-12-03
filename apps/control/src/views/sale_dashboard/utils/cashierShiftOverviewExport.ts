import type { CashierShiftOverview } from "../../../../../../shared/cashierShiftOverview";
import type {
  OperationCurrency,
  OperationRecord,
} from "../../../../../../shared/posOperations";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../../utils/salesTable";
import { saleReferenceLabel } from "../../../utils/saleReference";
import type { ExportCell } from "../../../utils/tableExport";

type Translate = (key: string) => string;
export type OverviewExportFilter = { label: string; value: string };

// A common row schema keeps every displayed section usable in both CSV and Excel.
// Monetary values are major units, with an explicit currency; counts stay numeric.
export function cashierShiftOverviewExport(
  report: CashierShiftOverview,
  t: Translate,
  filters: OverviewExportFilter[] = [],
) {
  const headers = [
    "shiftOverview.exportSection",
    "overviewPrint.item",
    "overviewPrint.value",
    "sales.columns.currency",
    "operations.reference",
    "operations.report.date",
    "shiftOverview.exportOperator",
    "sales.columns.note",
  ].map(t);
  const rows: ExportCell[][] = [];
  const shift = report.record;
  const reference = saleReferenceLabel(shift);
  const stamp = (value: string) => formatSaleTimestamp(value, shift.timezone);
  function row(
    section: string,
    item: string,
    value: ExportCell,
    currency = "",
    ref = reference,
    date = "",
    operator = "",
    notes = "",
  ) {
    rows.push([section, item, value, currency, ref, date, operator, notes]);
  }
  function amount(
    section: string,
    item: string,
    value: number | null | undefined,
    currency: OperationCurrency = shift.base_currency,
  ) {
    row(
      section,
      item,
      value == null
        ? t("shiftOverview.unavailable")
        : value / (currency === "USD" ? 100 : 1),
      currency,
    );
  }
  function metadata(record: OperationRecord, section: string) {
    const ref = saleReferenceLabel(record);
    const field = (key: string, value: string) =>
      row(section, t(key), value, "", ref);
    field("operations.reference", ref);
    field("operations.report.date", formatBusinessDate(record.business_date));
    field("salesDashboard.branch", record.branch_name);
    if (record.profile_name)
      field("salesDashboard.register", record.profile_name);
    field(
      "salesDashboard.status",
      t(record.closed_at ? "operations.closed" : "operations.open"),
    );
    row(
      section,
      t("operations.openedAt"),
      formatSaleTimestamp(record.opened_at, record.timezone),
      "",
      ref,
      "",
      record.opened_by_name || "—",
    );
    if (record.closed_at)
      row(
        section,
        t("operations.closedAt"),
        formatSaleTimestamp(record.closed_at, record.timezone),
        "",
        ref,
        "",
        record.closed_by_name || "—",
      );
  }
  row(
    t("shiftOverview.title"),
    t("shiftOverview.dataAsOf"),
    stamp(report.generated_at),
  );
  filters.forEach((filter) =>
    row(t("salesDashboard.filters"), filter.label, filter.value),
  );
  if (report.working_day)
    metadata(report.working_day, t("shiftOverview.workingDay"));
  else
    row(
      t("shiftOverview.workingDay"),
      t("shiftOverview.workingDay"),
      t("shiftOverview.noDay"),
    );
  metadata(shift, t("shiftOverview.cashierShift"));

  const performance = t("shiftOverview.performance");
  amount(performance, t("salesDashboard.salesRevenue"), report.totals.revenue);
  row(performance, t("operations.paidBills"), report.totals.paid_bills);
  amount(
    performance,
    t("operations.report.averagePaidBill"),
    report.totals.average,
  );
  amount(performance, t("salesDashboard.refunds"), report.totals.refunds);
  if (report.totals.incomplete)
    row(
      performance,
      t("shiftOverview.unavailable"),
      t("shiftOverview.incomplete"),
    );

  const drawerSection = t("shiftOverview.drawer");
  for (const currency of ["USD", "KHR"] as const) {
    const drawers = report.drawers.filter(
      (drawer) => drawer.currency === currency,
    );
    if (!drawers.length) continue;
    for (const [key, label] of [
      ["opening_minor", "operations.report.openingCash"],
      ["sales_minor", "operations.report.cashSales"],
      ["cash_in_minor", "operations.movementKinds.cash_in"],
      ["cash_out_minor", "operations.movementKinds.cash_out"],
      ["expected_minor", "shiftOverview.expectedCash"],
    ] as const)
      amount(
        drawerSection,
        t(label),
        drawers.reduce((total, drawer) => total + (drawer[key] || 0), 0),
        currency,
      );
    for (const drawer of drawers) {
      amount(
        drawerSection,
        `${drawer.payment_type_name} · ${t("operations.expected")}`,
        drawer.expected_minor,
        currency,
      );
      if (shift.closed_at) {
        amount(
          drawerSection,
          `${drawer.payment_type_name} · ${t("operations.declared")}`,
          drawer.declared_minor,
          currency,
        );
        amount(
          drawerSection,
          `${drawer.payment_type_name} · ${t("operations.variance")}`,
          drawer.variance_minor,
          currency,
        );
      }
    }
  }
  if (!report.drawers.length)
    row(drawerSection, drawerSection, t("operations.report.noCashDrawers"));

  const activity = t("shiftOverview.activity");
  for (const movement of report.movements)
    row(
      activity,
      t("operations.movementKinds." + movement.kind),
      movement.amount_minor / (movement.currency === "USD" ? 100 : 1),
      movement.currency,
      reference,
      stamp(movement.created_at),
      movement.created_by_name || "—",
      movement.reason || "",
    );
  if (!report.movements.length)
    row(activity, activity, t("operations.report.noCashMovements"));

  const breakdown = t("operations.report.saleBreakdown");
  for (const [key, label] of [
    ["billed", "shiftOverview.beforeVoids"],
    ["refunds", "salesDashboard.refunds"],
    ["discounts", "shiftOverview.netDiscounts"],
    ["tax", "salesDashboard.totalVat"],
    ["tips", "salesDashboard.tips"],
    ["rounding", "salesDashboard.currencyRounding"],
    ["revenue", "salesDashboard.salesRevenue"],
  ] as const)
    amount(breakdown, t(label), report.totals[key]);

  const payments = t("shiftOverview.payments");
  for (const currency of ["USD", "KHR"] as const) {
    const methods = report.payments.filter(
      (payment) => payment.currency === currency,
    );
    if (!methods.length) continue;
    amount(
      payments,
      t("operations.netPayments"),
      methods.reduce((total, method) => total + method.amount_minor, 0),
      currency,
    );
    methods.forEach((method) =>
      amount(payments, method.payment_type_name, method.amount_minor, currency),
    );
  }
  if (!report.payments.length)
    row(payments, payments, t("salesDashboard.noRows"));
  return { headers, rows };
}
