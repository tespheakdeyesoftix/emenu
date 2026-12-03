import type {
  OperationCurrency,
  OperationReportBill,
  OperationSalesTotal,
  OperationSummaryReport,
  OperationReportType,
} from "../../../../../../shared/posOperations";
import { additionalOperationReportContent } from "./operationAdditionalReports";
import {
  defaultOperationSummaryVisibility,
  type OperationSummaryVisibility,
  type OperationSummarySection,
} from "./operationSummaryPreferences";
import { formatPosAmount } from "../../../utils/currency";
import { saleReferenceLabel } from "../../../utils/saleReference";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../../utils/salesTable";

export type ReportValue = { label: string; value: string; emphasis?: boolean };
export type OperationSummaryPaper = "a4" | "receipt80";

export function prepareOperationSummaryReceipt(doc: Document) {
  // The hidden print frame is short; its scrollbar must not narrow the paper.
  doc.documentElement.style.overflow = "hidden";
  const report = doc.querySelector<HTMLElement>(".operation-summary");
  if (!report) throw Error("The report print layout is incomplete.");
  // CSS does not support an auto-height roll size. Measure after fonts load,
  // including the printer margins, so the report prints as one receipt.
  const height =
    Math.ceil((report.getBoundingClientRect().height * 25.4) / 96) + 8;
  const style = doc.createElement("style");
  style.textContent = `@page{size:80mm ${height}mm;margin:3mm}`;
  doc.head.append(style);
}
type ReportTable = {
  key?: OperationSummarySection;
  title: string;
  columns: { label: string; numeric?: boolean }[];
  rows: string[][];
  empty: string;
  total?: string[];
};
export type OperationReportSection = { title: string; rows: ReportValue[] };
export type OperationSummaryContent = {
  locale: string;
  title: string;
  reference: string;
  metadata: ReportValue[];
  breakdownTitle: string;
  counts: ReportValue[];
  breakdowns: { currency: OperationCurrency; rows: ReportValue[] }[];
  tables: ReportTable[];
  note?: string;
  sections?: OperationReportSection[];
  summaries?: OperationReportSection[];
};

export function operationSummaryContent(
  report: OperationSummaryReport,
  _business: string,
  locale: string,
  t: (key: string) => string,
  reportType: OperationReportType = "sales",
): OperationSummaryContent {
  const record = report.record;
  const text = (key: string) => t("operations.report." + key);
  const time = (value: string | null) =>
    formatSaleTimestamp(value, record.timezone) || "—";
  const totals = new Map<OperationCurrency, OperationSalesTotal>();
  for (const row of report.sales) {
    const total = totals.get(row.currency) ?? {
      currency: row.currency,
      exchange_rate: row.exchange_rate,
      paid_bills: 0,
      guests: 0,
      billed_minor: 0,
      amount_minor: 0,
      subtotal_minor: 0,
      discount_minor: 0,
      tax_minor: 0,
      tip_minor: 0,
      currency_rounding_minor: 0,
      refunds_minor: 0,
      refund_count: 0,
    };
    for (const key of [
      "paid_bills",
      "guests",
      "billed_minor",
      "amount_minor",
      "subtotal_minor",
      "discount_minor",
      "tax_minor",
      "tip_minor",
      "currency_rounding_minor",
      "refunds_minor",
      "refund_count",
    ] as const)
      total[key] += row[key] ?? 0;
    totals.set(row.currency, total);
  }
  if (!totals.size)
    totals.set(record.base_currency, {
      currency: record.base_currency,
      exchange_rate: 1,
      paid_bills: 0,
      guests: 0,
      billed_minor: 0,
      amount_minor: 0,
      subtotal_minor: 0,
      discount_minor: 0,
      tax_minor: 0,
      tip_minor: 0,
      currency_rounding_minor: 0,
      refunds_minor: 0,
      refund_count: 0,
    });
  const amount = (value: number, currency: OperationCurrency) =>
    formatPosAmount(value, currency);
  const billAmount = (bill: OperationReportBill) =>
    amount(
      bill.total_minor +
        (bill.tip_minor ?? 0) +
        (bill.currency_rounding_minor ?? 0),
      bill.currency,
    );
  const content: OperationSummaryContent = {
    locale: locale === "km" ? "km" : "en",
    title: text("saleSummary"),
    reference: saleReferenceLabel(record),
    metadata: [
      { label: text("date"), value: formatBusinessDate(record.business_date) },
      { label: t("sales.columns.branch"), value: record.branch_name },
      {
        label: t("selling.profile"),
        value: record.profile_name || report.profiles.join(", ") || "—",
      },
      { label: t("operations.openedBy"), value: record.opened_by_name || "—" },
      { label: t("operations.openedAt"), value: time(record.opened_at) },
      {
        label: t("sales.columns.closedBy"),
        value: record.closed_by_name || "—",
      },
      { label: t("operations.closedAt"), value: time(record.closed_at) },
    ],
    breakdownTitle: text("saleBreakdown"),
    counts: [
      {
        label: text("totalTransactions"),
        value: String(
          [...totals.values()].reduce((sum, row) => sum + row.paid_bills, 0),
        ),
      },
      {
        label: text("totalGuests"),
        value: String(
          [...totals.values()].reduce((sum, row) => sum + row.guests, 0),
        ),
      },
    ],
    breakdowns: [...totals.values()].map((row) => ({
      currency: row.currency,
      rows: [
        {
          label: text("averagePaidBill"),
          value: row.paid_bills
            ? amount(
                Math.round(row.billed_minor / row.paid_bills),
                row.currency,
              )
            : "—",
        },
        {
          label: t("sales.columns.subtotal"),
          value: amount(row.subtotal_minor, row.currency),
        },
        {
          label: text("totalDiscount"),
          value: amount(row.discount_minor, row.currency),
        },
        ...report.taxes
          .filter((tax) => tax.currency === row.currency)
          .map((tax) => ({
            label:
              (tax.name ||
                text(tax.slot ? "tax" : "otherTax") +
                  (tax.slot ? " " + tax.slot : "")) +
              (tax.rate == null ? "" : " (" + tax.rate + "%)"),
            value: amount(tax.amount_minor, row.currency),
          })),
        {
          label: text("totalTax"),
          value: amount(row.tax_minor, row.currency),
          emphasis: true,
        },
        { label: text("totalTip"), value: amount(row.tip_minor, row.currency) },
        {
          label: t("sales.columns.currencyRounding"),
          value: amount(row.currency_rounding_minor, row.currency),
        },
        {
          label: text("totalRevenue"),
          value: amount(
            row.amount_minor + row.tip_minor + row.currency_rounding_minor,
            row.currency,
          ),
          emphasis: true,
        },
      ],
    })),
    tables: [
      {
        key: "revenue",
        title: text("revenueGroups"),
        columns: [
          { label: text("revenueGroup") },
          { label: text("amount"), numeric: true },
        ],
        rows: report.revenue_groups.map((group) => [
          group.name ||
            text(group.id === "__adjustment" ? "adjustment" : "unassigned"),
          amount(group.amount_minor, group.currency),
        ]),
        empty: text("noRevenueGroups"),
      },
      {
        key: "payments",
        title: text("paymentBreakdown"),
        columns: [
          { label: t("operations.paymentType") },
          { label: text("amount"), numeric: true },
        ],
        rows: report.payments.map((payment) => [
          payment.payment_type_name,
          amount(payment.amount_minor, payment.currency),
        ]),
        empty: t("saleDetail.noPayments"),
      },
      {
        key: "transactions",
        title: text("transactions"),
        columns: [
          { label: text("invoiceNumber") },
          { label: text("closeTime") },
          { label: t("sales.columns.discount"), numeric: true },
          { label: text("amount"), numeric: true },
        ],
        rows: report.transactions.map((bill) => [
          saleReferenceLabel(bill),
          time(bill.at),
          amount(bill.discount_minor ?? 0, bill.currency),
          billAmount(bill),
        ]),
        empty: text("noTransactions"),
      },
      {
        key: "voids",
        title: text("voidBills"),
        columns: [
          { label: text("invoiceNumber") },
          { label: text("closeTime") },
          { label: text("reason") },
          { label: t("sales.columns.discount"), numeric: true },
          { label: text("amount"), numeric: true },
        ],
        rows: report.void_bills.map((bill) => [
          saleReferenceLabel(bill),
          time(bill.at),
          bill.reason?.trim() || text("noReason"),
          amount(bill.discount_minor ?? 0, bill.currency),
          billAmount(bill),
        ]),
        empty: text("noVoidBills"),
      },
    ],
  };
  return additionalOperationReportContent(
    report,
    content,
    reportType,
    locale,
    t,
  );
}

const escapeHtml = (value: string) =>
  value
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");

export function operationSummaryHtml(
  content: OperationSummaryContent,
  paper: OperationSummaryPaper = "a4",
  visibility: OperationSummaryVisibility = defaultOperationSummaryVisibility(),
) {
  const e = escapeHtml;
  const receipt = paper === "receipt80";
  const values = (rows: ReportValue[]) =>
    `<dl>${rows.map((row) => `<div${row.emphasis ? ' class="emphasis"' : ""}><dt>${e(row.label)}</dt><dd>${e(row.value)}</dd></div>`).join("")}</dl>`;
  const table = (section: ReportTable) => {
    const cells = (row: string[]) =>
      row
        .map(
          (cell, index) =>
            `<td${section.columns[index].numeric ? ' class="number"' : ""}>${e(cell)}</td>`,
        )
        .join("");
    return `<section><h2>${e(section.title)}</h2><table><thead><tr>${section.columns.map((column) => `<th scope="col"${column.numeric ? ' class="number"' : ""}>${e(column.label)}</th>`).join("")}</tr></thead><tbody>${section.rows.length ? section.rows.map((row) => `<tr>${cells(row)}</tr>`).join("") : `<tr><td class="empty" colspan="${section.columns.length}">${e(section.empty)}</td></tr>`}${section.total ? `<tr class="emphasis">${cells(section.total)}</tr>` : ""}</tbody></table></section>`;
  };
  const sections = (items: OperationReportSection[] = []) =>
    items
      .map(
        (section) =>
          `<section><h2>${e(section.title)}</h2>${values(section.rows)}</section>`,
      )
      .join("");
  return `<!doctype html><html lang="${e(content.locale)}"><head><meta charset="utf-8"><meta name="referrer" content="no-referrer"><title>${e(content.title + " · " + content.reference)}</title><style>
/*FONT_FACES*/
@page{size:${receipt ? "80mm 297mm;margin:3mm" : "A4 portrait;margin:12mm"}}*{box-sizing:border-box}body{margin:0;color:#111;background:#fff;font:10pt InterVar,"eMenu Khmer",Arial,sans-serif;line-height:1.55}.operation-summary{max-width:186mm;margin:0 auto;padding:0 1mm}header{text-align:center;border-bottom:1px dashed #555;padding-bottom:4mm;margin-bottom:4mm;break-inside:avoid}.business{font-weight:600;font-size:11pt;margin:0 0 2mm}h1{font-size:18pt;margin:0}header h2{font-size:13pt;margin:1mm 0;border:0;padding:0}.reference{font-weight:600;margin:1mm 0 0;overflow-wrap:anywhere}h2{font-size:11pt;margin:4mm 0 2mm;padding:2mm 0;border-top:1px dashed #555;border-bottom:1px dashed #555;break-after:avoid}h3{font-size:10pt;margin:3mm 0 1mm}dl{margin:0}dl>div{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:4mm;padding:.6mm 0;break-inside:avoid}dt,dd{margin:0;overflow-wrap:anywhere}dd{text-align:right;font-variant-numeric:tabular-nums}.emphasis{font-weight:700}.emphasis:last-child{border-top:1px solid #ddd;margin-top:1mm;padding-top:1.5mm}table{width:100%;border-collapse:collapse;font-size:9pt}thead{display:table-header-group}th,td{text-align:left;vertical-align:top;padding:1.5mm 1mm;border-bottom:1px solid #e5e5e5;overflow-wrap:anywhere;white-space:pre-wrap}th{font-weight:600}tr{break-inside:avoid}.number{text-align:right;white-space:nowrap;font-variant-numeric:tabular-nums}.empty{color:#555;text-align:center;padding:3mm}main>section:last-child:after{content:"";display:block;margin-top:4mm;border-bottom:3px double #555}
@media screen{body{padding:${receipt ? "3mm" : "6mm"}}}@media print{body{padding:0}}
${receipt ? `body{font-size:9pt}.operation-summary{max-width:74mm;padding:0}header{padding-bottom:3mm;margin-bottom:3mm}.business{font-size:10pt}h1{font-size:14pt}header h2{font-size:11pt}h2,h3{font-size:10pt}h2{margin-top:3mm;padding:1.5mm 0}dl>div{gap:2mm}table{table-layout:fixed;font-size:8pt}th,td{padding:1.5mm .5mm}.number{width:24%;white-space:normal;overflow-wrap:anywhere}@media screen{body{padding:3mm}}` : ""}
</style></head><body><main class="operation-summary">${visibility.header ? `<header><h1>${e(content.title)}</h1><p class="reference">${e(content.reference)}</p></header>` : ""}${visibility.metadata ? values(content.metadata) : ""}${content.note ? `<p class="report-note">${e(content.note)}</p>` : ""}${content.breakdownTitle && visibility.summary ? `<section><h2>${e(content.breakdownTitle)}</h2>${values(content.counts)}${content.breakdowns.map((group) => `${content.breakdowns.length > 1 ? `<h3>${e(group.currency)}</h3>` : ""}${values(group.rows)}`).join("")}</section>` : ""}${sections(content.sections)}${content.tables
    .filter((section) => !section.key || visibility[section.key])
    .map(table)
    .join("")}${sections(content.summaries)}</main></body></html>`;
}
