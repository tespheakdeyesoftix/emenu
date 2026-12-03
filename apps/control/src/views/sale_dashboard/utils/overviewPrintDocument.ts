import type {
  DashboardReport,
  DashboardBreakdown,
  DashboardReviewKind,
} from "../../../../../../shared/posDashboard";
import type { CashierShiftOverview } from "../../../../../../shared/cashierShiftOverview";
import { formatPosAmount } from "../../../utils/currency";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../../utils/salesTable";
import { saleReferenceLabel } from "../../../utils/saleReference";
import {
  saleSummaryPrintHtml,
  type SaleSummaryPrintContent,
} from "../../reports/sale_reports/services/saleSummaryPrintHtml";

type Translate = (
  key: string,
  params?: Record<string, string | number>,
) => string;
export type OverviewPrintSelection = Record<string, boolean>;
export type OverviewPrintValue = {
  label: string;
  value: string;
  note?: string;
};
export type OverviewPrintTable = {
  kind: "table";
  key: string;
  title: string;
  columns: { label: string; numeric?: boolean }[];
  rows: string[][];
  note?: string;
  total?: string[];
};
export type OverviewPrintSection =
  | OverviewPrintTable
  | { kind: "kpis"; key: string; title: string; values: OverviewPrintValue[] }
  | {
      kind: "chart";
      key: string;
      title: string;
      image: string;
      legend: { label: string; color: string }[];
    };
export type OverviewPrintDocument = {
  title: string;
  locale: string;
  period: string;
  group: string;
  filters: OverviewPrintValue[];
  sections: OverviewPrintSection[];
  warning?: string;
  footer: SaleSummaryPrintContent["footer"];
  empty: string;
};
export type OverviewPrintContext = {
  locale: string;
  t: Translate;
  footer: SaleSummaryPrintContent["footer"];
};
export type DashboardPrintView = {
  metrics: OverviewPrintValue[];
  summary: OverviewPrintValue[];
  trendMetric: string;
  productSort: string;
  groupBy: string;
  reviewKinds: DashboardReviewKind[];
  chartImage?: string;
  chartLegend: { label: string; color: string }[];
};
export type ShiftPrintView = {
  metrics: OverviewPrintValue[];
  breakdown: OverviewPrintValue[];
  drawers: {
    currency: "USD" | "KHR";
    opening: number;
    sales: number;
    cashIn: number;
    cashOut: number;
    expected: number;
    rows: CashierShiftOverview["drawers"];
  }[];
  payments: {
    currency: "USD" | "KHR";
    total: number;
    rows: CashierShiftOverview["payments"];
  }[];
  branch: string;
  profile: string;
  status: string;
};

export function dashboardPrintDocument(
  report: DashboardReport,
  view: DashboardPrintView,
  selected: OverviewPrintSelection,
  context: OverviewPrintContext,
): OverviewPrintDocument {
  const { t, locale } = context,
    txt = (key: string) => t("salesDashboard." + key),
    currency = report.meta.currency;
  const amount = (n: number | null) =>
      n === null ? "—" : formatPosAmount(n, currency),
    number = (n: number) =>
      new Intl.NumberFormat(locale, { maximumFractionDigits: 3 }).format(n);
  const time = (s: string | null) =>
    formatSaleTimestamp(s, report.meta.timezone) || "—";
  const sections: OverviewPrintSection[] = [];
  const table = (
    key: string,
    title: string,
    columns: OverviewPrintTable["columns"],
    rows: string[][],
    note?: string,
  ) => {
    if (selected[key])
      sections.push({ kind: "table", key, title, columns, rows, note });
  };
  const values = (key: string, title: string, rows: OverviewPrintValue[]) =>
    table(
      key,
      title,
      [
        { label: t("overviewPrint.item") },
        { label: t("overviewPrint.value"), numeric: true },
      ],
      rows.map((r) => [r.label, r.value]),
    );
  if (selected.kpis)
    sections.push({
      kind: "kpis",
      key: "kpis",
      title: txt("kpis"),
      values: view.metrics,
    });
  if (selected.trend && view.chartImage)
    sections.push({
      kind: "chart",
      key: "trend",
      title: txt(view.trendMetric === "net" ? "dailyRevenue" : "dailyBills"),
      image: view.chartImage,
      legend: view.chartLegend,
    });
  values("summary", txt("salesSummary"), view.summary);
  if (selected.live) {
    values("live", txt("live"), [
      { label: txt("openBills"), value: number(report.live.open_count) },
      {
        label: txt("outstanding"),
        value: amount(report.live.outstanding_minor),
      },
      {
        label: txt("occupied"),
        value: `${report.live.occupied_tables} / ${report.live.total_tables}`,
      },
      { label: txt("activeShifts"), value: number(report.live.shifts.length) },
      ...report.live.statuses.map((r) => ({
        label: t("selling.statuses." + r.status),
        value: `${number(r.count)} · ${amount(r.amount_minor)}`,
      })),
    ]);
    table(
      "live",
      txt("oldest"),
      [
        { label: txt("receipt") },
        { label: txt("customerTable") },
        { label: txt("register") },
        { label: txt("status") },
        { label: txt("time") },
        { label: txt("amount"), numeric: true },
      ],
      report.live.oldest.map((r) => [
        saleReferenceLabel(r),
        [r.customer_name, r.table_label].filter(Boolean).join(" · "),
        [r.branch_name, r.profile_name].join(" · "),
        t("selling.statuses." + r.status),
        time(r.created_at),
        amount(r.reporting_minor),
      ]),
    );
    table(
      "live",
      txt("activeShifts"),
      [
        { label: txt("receipt") },
        { label: txt("branch") },
        { label: txt("register") },
        { label: txt("cashiers") },
        { label: t("operations.openedAt") },
      ],
      report.live.shifts.map((r) => [
        saleReferenceLabel(r),
        r.branch_name,
        r.profile_name,
        r.cashier || txt("unknown"),
        time(r.opened_at),
      ]),
    );
  }
  function ranking(
    key: string,
    title: string,
    rows: DashboardBreakdown[],
    mode: "standard" | "products" | "performance" | "payments" = "standard",
  ) {
    const previous =
      selected.comparison && rows.some((r) => r.previous_minor !== undefined);
    const cols = [
      { label: t("overviewPrint.item") },
      { label: txt(mode === "products" ? "quantity" : "bills"), numeric: true },
      { label: txt(mode === "payments" ? "collected" : "net"), numeric: true },
      ...(mode === "performance"
        ? [{ label: txt("average"), numeric: true }]
        : []),
      ...(mode === "payments"
        ? [{ label: t("overviewPrint.originalCurrencies") }]
        : []),
      ...(previous ? [{ label: txt("previous"), numeric: true }] : []),
    ];
    table(
      key,
      title,
      cols,
      rows.map((r) => [
        r.id === "__adjustment" ? txt("adjustment") : r.name || txt("unknown"),
        number(mode === "products" ? r.quantity : r.count),
        amount(r.net_minor),
        ...(mode === "performance"
          ? [
              r.count
                ? amount(Math.round((r.billed_minor ?? r.net_minor) / r.count))
                : "—",
            ]
          : []),
        ...(mode === "payments"
          ? [
              (r.original || [])
                .map((p) => formatPosAmount(p.amount_minor, p.currency))
                .join(" · ") || "—",
            ]
          : []),
        ...(previous
          ? [r.previous_minor === undefined ? "—" : amount(r.previous_minor)]
          : []),
      ]),
    );
  }
  ranking("saleTypes", txt("saleTypes"), report.breakdowns.sale_types);
  ranking("payments", txt("payments"), report.breakdowns.payments, "payments");
  ranking(
    "topProducts",
    txt("topProducts") +
      " · " +
      txt(view.productSort === "revenue" ? "revenue" : "quantity"),
    view.productSort === "revenue"
      ? report.breakdowns.products
      : report.breakdowns.products_by_quantity,
    "products",
  );
  ranking(
    "mix",
    txt(view.groupBy === "categories" ? "categories" : "revenueGroups"),
    view.groupBy === "categories"
      ? report.breakdowns.categories
      : report.breakdowns.revenue_groups,
    "products",
  );
  ranking(
    "branches",
    txt("branches"),
    report.breakdowns.branches,
    "performance",
  );
  ranking(
    "cashiers",
    txt("cashiers"),
    report.breakdowns.cashiers,
    "performance",
  );
  ranking("delivery", txt("delivery"), report.breakdowns.delivery);
  values(
    "controls",
    txt("controls"),
    view.reviewKinds.map((key) => ({
      label: t("salesDashboard.reviewKinds." + key),
      value: number(report.controls[key]),
    })),
  );
  table(
    "recent",
    txt("recent"),
    [
      "time",
      "receipt",
      "register",
      "customerTable",
      "saleType",
      "status",
      "payments",
      "amount",
    ].map((key) => ({ label: txt(key), numeric: key === "amount" })),
    report.recent.map((r) => [
      time(r.status === "paid" ? r.settled_at || r.created_at : r.created_at),
      saleReferenceLabel(r),
      [r.branch_name, r.profile_name].join(" · "),
      [r.customer_name, r.table_label].filter(Boolean).join(" · "),
      r.sale_type_name,
      t(
        "selling.statuses." +
          (r.reverses_sale_id
            ? "reversal"
            : r.reversed_by_sale_id
              ? "reversed"
              : r.status),
      ),
      r.payment_methods.join(" · ") || "—",
      amount(r.reporting_minor),
    ]),
  );
  const filters = [
    ...(report.meta.branch_id
      ? [
          {
            label: txt("branch"),
            value:
              report.options.branches.find(
                (r) => r.id === report.meta.branch_id,
              )?.name || report.meta.branch_id,
          },
        ]
      : []),
    ...(report.meta.profile_id
      ? [
          {
            label: txt("register"),
            value:
              report.options.profiles.find(
                (r) => r.id === report.meta.profile_id,
              )?.name || report.meta.profile_id,
          },
        ]
      : []),
    ...(selected.comparison && report.meta.previous_from
      ? [
          {
            label: txt("comparison"),
            value: `${formatBusinessDate(report.meta.previous_from)} - ${formatBusinessDate(report.meta.previous_to || "")}`,
          },
        ]
      : []),
  ];
  const warnings = [
    report.meta.incomplete_sales
      ? t("salesDashboard.incomplete", { count: report.meta.incomplete_sales })
      : "",
    selected.live && report.live.incomplete_sales
      ? t("salesDashboard.incomplete", { count: report.live.incomplete_sales })
      : "",
  ].filter(Boolean);
  return {
    title: txt("title"),
    locale,
    period: `${t("saleSummary.groups.date")}: ${formatBusinessDate(report.meta.from)} - ${formatBusinessDate(report.meta.to)}`,
    group: t("salesDashboard.currency", { currency }),
    filters,
    sections,
    warning: [...new Set(warnings)].join(" "),
    footer: context.footer,
    empty: txt("noRows"),
  };
}

export function shiftOverviewPrintDocument(
  report: CashierShiftOverview,
  view: ShiftPrintView,
  selected: OverviewPrintSelection,
  context: OverviewPrintContext,
): OverviewPrintDocument {
  const { t, locale } = context,
    r = report.record,
    sections: OverviewPrintSection[] = [];
  const time = (value: string | null, timezone = r.timezone) =>
    formatSaleTimestamp(value, timezone) || "—";
  const money = (
    value: number | null | undefined,
    currency: "USD" | "KHR" = r.base_currency,
  ) =>
    value == null
      ? t("shiftOverview.unavailable")
      : formatPosAmount(value, currency);
  const table = (
    key: string,
    title: string,
    columns: OverviewPrintTable["columns"],
    rows: string[][],
    total?: string[],
  ) => {
    if (selected[key])
      sections.push({ kind: "table", key, title, columns, rows, total });
  };
  const values = (key: string, title: string, rows: OverviewPrintValue[]) =>
    table(
      key,
      title,
      [
        { label: t("overviewPrint.item") },
        { label: t("overviewPrint.value"), numeric: true },
      ],
      rows.map((v) => [v.label, v.value]),
    );
  const details = (record: typeof r) => [
    { label: t("salesDashboard.receipt"), value: saleReferenceLabel(record) },
    {
      label: t("salesDashboard.businessDate"),
      value: formatBusinessDate(record.business_date),
    },
    { label: t("salesDashboard.branch"), value: record.branch_name },
    ...(record.profile_name
      ? [{ label: t("salesDashboard.register"), value: record.profile_name }]
      : []),
    {
      label: t("shiftOverview.status"),
      value: t(record.closed_at ? "operations.closed" : "operations.open"),
    },
    {
      label: t("operations.openedAt"),
      value: time(record.opened_at, record.timezone),
    },
    { label: t("operations.openedBy"), value: record.opened_by_name || "—" },
    ...(record.closed_at
      ? [
          {
            label: t("operations.closedAt"),
            value: time(record.closed_at, record.timezone),
          },
          {
            label: t("overviewPrint.closedBy"),
            value: record.closed_by_name || "—",
          },
        ]
      : []),
  ];
  if (selected.context) {
    values(
      "context",
      t("shiftOverview.workingDay"),
      report.working_day
        ? details(report.working_day)
        : [
            {
              label: t("shiftOverview.workingDay"),
              value: t("shiftOverview.noDay"),
            },
          ],
    );
    values("context", t("shiftOverview.cashierShift"), details(r));
  }
  if (selected.performance)
    sections.push({
      kind: "kpis",
      key: "performance",
      title: t("shiftOverview.performance"),
      values: view.metrics,
    });
  if (selected.drawer) {
    if (!view.drawers.length)
      values("drawer", t("shiftOverview.drawer"), [
        {
          label: t("shiftOverview.drawer"),
          value: t("operations.report.noCashDrawers"),
        },
      ]);
    for (const g of view.drawers) {
      values("drawer", t("shiftOverview.drawer") + " · " + g.currency, [
        {
          label: t("operations.report.openingCash"),
          value: money(g.opening, g.currency),
        },
        {
          label: t("operations.report.cashSales"),
          value: money(g.sales, g.currency),
        },
        {
          label: t("operations.movementKinds.cash_in"),
          value: money(g.cashIn, g.currency),
        },
        {
          label: t("operations.movementKinds.cash_out"),
          value: money(g.cashOut, g.currency),
        },
        {
          label: t("shiftOverview.expectedCash"),
          value: money(g.expected, g.currency),
        },
      ]);
      table(
        "drawer",
        t("shiftOverview.drawer") + " · " + g.currency,
        [
          { label: t("salesDashboard.payments") },
          { label: t("shiftOverview.expectedCash"), numeric: true },
          ...(r.closed_at
            ? [
                { label: t("operations.declared"), numeric: true },
                { label: t("operations.variance"), numeric: true },
              ]
            : []),
        ],
        g.rows.map((row) => [
          row.payment_type_name,
          money(row.expected_minor, row.currency),
          ...(r.closed_at
            ? [
                money(row.declared_minor, row.currency),
                money(row.variance_minor, row.currency),
              ]
            : []),
        ]),
      );
    }
  }
  table(
    "activity",
    t("shiftOverview.activity"),
    [
      { label: t("salesDashboard.time") },
      { label: t("overviewPrint.item") },
      { label: t("salesDashboard.actor") },
      { label: t("salesDashboard.reason") },
      { label: t("salesDashboard.amount"), numeric: true },
    ],
    report.movements.map((row) => [
      time(row.created_at),
      t("operations.movementKinds." + row.kind),
      row.created_by_name || "—",
      row.reason || "—",
      money(row.amount_minor, row.currency),
    ]),
  );
  values("breakdown", t("operations.report.saleBreakdown"), [
    ...view.breakdown,
    {
      label: t("salesDashboard.salesRevenue"),
      value: money(report.totals.revenue),
    },
  ]);
  if (selected.payments) {
    if (!view.payments.length)
      values("payments", t("shiftOverview.payments"), [
        {
          label: t("shiftOverview.payments"),
          value: t("salesDashboard.noRows"),
        },
      ]);
    for (const group of view.payments)
      table(
        "payments",
        t("shiftOverview.payments") + " · " + group.currency,
        [
          { label: t("salesDashboard.payments") },
          { label: t("salesDashboard.amount"), numeric: true },
        ],
        group.rows.map((row) => [
          row.payment_type_name,
          money(row.amount_minor, group.currency),
        ]),
        [t("saleAnalytics.columnTotal"), money(group.total, group.currency)],
      );
  }
  const filters = [
    ...(view.branch
      ? [{ label: t("salesDashboard.branch"), value: r.branch_name }]
      : []),
    ...(view.profile
      ? [{ label: t("salesDashboard.register"), value: r.profile_name || "—" }]
      : []),
    ...(view.status
      ? [
          {
            label: t("shiftOverview.status"),
            value: t(
              "shiftOverview." +
                (view.status === "open" ? "current" : "closed"),
            ),
          },
        ]
      : []),
    { label: t("shiftOverview.cashierShift"), value: saleReferenceLabel(r) },
  ];
  return {
    title: t("shiftOverview.title"),
    locale,
    period: `${t("salesDashboard.businessDate")}: ${formatBusinessDate(r.business_date)}`,
    group: [r.profile_name, saleReferenceLabel(r)].filter(Boolean).join(" · "),
    filters,
    sections,
    warning: report.totals.incomplete
      ? t("shiftOverview.incomplete")
      : undefined,
    footer: context.footer,
    empty: t("salesDashboard.noRows"),
  };
}

const escape = (s: string) =>
  s
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
export function overviewPrintHtml(
  content: OverviewPrintDocument,
  selected: OverviewPrintSelection,
) {
  const e = escape;
  const blocks = content.sections
    .filter((s) => selected[s.key])
    .map((section) => {
      if (section.kind === "kpis")
        return `<section data-section="${e(section.key)}" class="kpis">${section.values.map((v) => `<div><span>${e(v.label)}</span><strong>${e(v.value)}</strong>${v.note ? `<p class="kpi-note">${e(v.note)}</p>` : ""}</div>`).join("")}</section>`;
      if (section.kind === "chart")
        return /^data:image\/(png|svg\+xml|jpeg)[;,]/.test(section.image)
          ? `<section data-section="${e(section.key)}" class="chart"><h2>${e(section.title)}</h2><div class="chart-legend">${section.legend.map((s) => `<span><i style="background:${/^#[0-9a-f]{6}$/i.test(s.color) ? s.color : "#64748b"}"></i>${e(s.label)}</span>`).join("")}</div><img alt="${e(section.title)}" src="${e(section.image)}"></section>`
          : "";
      const row = (values: string[], total = false) =>
        `<tr${total ? ' class="total"' : ""}>${section.columns.map((c, i) => `<td${c.numeric ? ' class="number"' : ""}>${e(values[i] || "")}</td>`).join("")}</tr>`;
      const n = section.columns.length;
      return `<table data-section="${e(section.key)}"><colgroup>${section.columns.map(() => `<col style="width:${100 / n}%">`).join("")}</colgroup><thead><tr><th class="section-title" colspan="${n}">${e(section.title)}</th></tr><tr>${section.columns.map((c) => `<th${c.numeric ? ' class="number"' : ""}>${e(c.label)}</th>`).join("")}</tr></thead><tbody>${section.rows.length ? section.rows.map((v) => row(v)).join("") : `<tr><td colspan="${n}" class="empty">${e(content.empty)}</td></tr>`}${section.total ? row(section.total, true) : ""}${section.note ? `<tr><td colspan="${n}" class="section-note">${e(section.note)}</td></tr>` : ""}</tbody></table>`;
    })
    .join("");
  const separator = content.period.indexOf(":");
  const filters = [
    ...(!selected.header
      ? [
          {
            label: separator < 0 ? "" : content.period.slice(0, separator),
            value:
              separator < 0
                ? content.period
                : content.period.slice(separator + 1).trim(),
          },
        ]
      : []),
    ...content.filters,
  ];
  const html = saleSummaryPrintHtml(
    {
      ...content,
      filters,
      kpis: [],
      chartTitle: "",
      columns: [{ key: "overview", label: "", numeric: false }],
      rows: [],
      totals: {},
    },
    {
      header: selected.header,
      filters: selected.filters,
      kpis: false,
      chart: false,
      footer: selected.footer,
      columns: ["overview"],
    },
  );
  return html
    .replace(
      /<table>.*?<\/table>/s,
      () =>
        `${content.warning ? `<p class="warning">${e(content.warning)}</p>` : ""}${blocks}`,
    )
    .replace(
      "</style>",
      ".section-title{padding-top:16px;background:white;font-size:12pt;text-align:left}.section-note,.kpi-note{font-size:8pt;color:#64748b;white-space:normal}.warning{padding:8px 12px;margin:0 0 12px;background:#fffbeb;border:1px solid #fde68a;color:#92400e;break-inside:avoid}table{margin-bottom:12px}.kpis{margin-top:12px}.chart{margin-top:12px}</style>",
    );
}
