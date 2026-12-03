import type { DashboardReport } from "../../../../../../shared/posDashboard";

export function salesDashboardCsv(report: DashboardReport, label: (key: string) => string) {
  const r = report, m = r.meta;
  const major = (value: number, currency = m.currency) => currency === "USD" ? value / 100 : value;
  const rows: unknown[][] = [[label("title")], [label("exportGenerated"), m.generated_at], [label("exportTimezone"), m.timezone],
    [label("exportCurrency"), m.currency], [label("from"), m.from], [label("to"), m.to],
    [label("branch"), r.options.branches.find(row => row.id === m.branch_id)?.name || label("allBranches")],
    [label("register"), r.options.profiles.find(row => row.id === m.profile_id)?.name || label("allRegisters")],
    [label("comparison"), m.previous_from, m.previous_to], [label("incompleteRecords"), m.incomplete_sales], [],
    [label("salesSummary"), label("currentPeriod"), label("comparisonPeriod")]];
  rows.push([label('salesRevenue'), major(r.summary.net_minor + r.summary.tax_minor), r.previous ? major(r.previous.net_minor + r.previous.tax_minor) : '']);
  const metrics = { gross_minor: "gross", net_minor: "net", discounts_minor: "discounts", refunds_minor: "refunds", tax_minor: "totalVat", tips_minor: "tips", currency_rounding_minor: "currencyRounding", rounding_minor: "rounding", collected_minor: "collected", completed_count: "bills", refund_count: "reversalCountLabel", guests: "guests", covered_bills: "coveredBills", average_minor: "average", conversion_rounding_minor: "reconciliation" } as const;
  for (const [key, title] of Object.entries(metrics)) { const field = key as keyof typeof metrics; rows.push([label(title), key.endsWith("_minor") ? major(r.summary[field]) : r.summary[field], r.previous ? key.endsWith("_minor") ? major(r.previous[field]) : r.previous[field] : ""]); }
  rows.push([], [label('vatBreakdown'), label('amount')]);
  for (const tax of r.tax_breakdown || []) {
    const name = tax.name || label(tax.slot === null ? 'unallocatedVat' : 'tax') + (tax.slot && tax.slot > 1 ? ' ' + tax.slot : '');
    rows.push([name + (tax.rate === null ? '' : ' (' + tax.rate + '%)'), major(tax.amount_minor)]);
  }
  rows.push([label('totalVat'), major(r.summary.tax_minor)]);
  rows.push([], [label("dailyRevenue"), label("net"), label("bills"), label("comparisonPeriod"), label("bills")]);
  for (const row of r.daily_trend || r.trend) rows.push([row.label, major(row.net_minor), row.count, r.previous ? major(row.previous_minor) : "", r.previous ? row.previous_count : ""]);
  const labels = { sale_types: "saleTypes", payments: "payments", products: "topProducts", products_by_quantity: "quantity", categories: "categories", revenue_groups: "revenueGroups", branches: "branches", cashiers: "cashiers", delivery: "delivery" };
  for (const [key, values] of Object.entries(r.breakdowns)) {
    rows.push([], [label(labels[key as keyof typeof labels]), label("amount"), label("bills"), label("quantity"), label("exportOriginalCurrency")]);
    for (const row of values) {
      rows.push([row.name || label(row.id === "__adjustment" ? "adjustment" : "unknown"), major(row.net_minor), row.count, row.quantity]);
      for (const original of row.original || []) rows.push([label("originalAmount"), major(original.amount_minor, original.currency), "", "", original.currency]);
    }
  }
  rows.push([], [label("live"), m.generated_at], [label("openBills"), r.live.open_count], [label("outstanding"), major(r.live.outstanding_minor)],
    [label("occupied"), r.live.occupied_tables], [label("activeShifts"), r.live.shifts.length], [label("incompleteRecords"), r.live.incomplete_sales], [], [label("controls")]);
  for (const [kind, count] of Object.entries(r.controls)) rows.push([label("reviewKinds." + kind), count]);
  const cell = (value: unknown) => {
    const raw = String(value ?? "");
    const safe = typeof value === "string" && /^[\s]*[=+@\-\t\r\n]/.test(raw) ? "'" + raw : raw;
    return '"' + safe.replaceAll('"', '""') + '"';
  };
  return "\uFEFF" + rows.map(row => row.map(cell).join(",")).join("\r\n");
}
export function exportSalesDashboard(report: DashboardReport, label: (key: string) => string) {
  const url = URL.createObjectURL(new Blob([salesDashboardCsv(report, label)], { type: "text/csv;charset=utf-8;" }));
  const link = document.createElement("a"); link.href = url; link.download = `pos-sales-${report.meta.from}-${report.meta.to}.csv`; link.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
