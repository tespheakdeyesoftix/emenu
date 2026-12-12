export type SaleSummaryPrintOptions = {
  header: boolean;
  filters: boolean;
  kpis: boolean;
  chart: boolean;
  footer: boolean;
  columns: string[];
};
export type SaleSummaryPrintContent = {
  title: string;
  locale: string;
  period: string;
  group: string;
  filters: { label: string; value: string }[];
  kpis: { label: string; value: string }[];
  chartTitle: string;
  chartImage?: string;
  chartLegend?: { label: string; color: string }[];
  columns: { key: string; label: string; numeric: boolean }[];
  columnBandSize?: number;
  rows: Record<string, string>[];
  totals: Record<string, string> | Record<string, string>[];
  empty: string;
  footer: {
    businessCode: { label: string; value: string };
    pageLabel: string;
    printed: string;
  };
};
const escapeHtml = (value: string) =>
  value
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");

export function saleSummaryPrintHtml(
  content: SaleSummaryPrintContent,
  options: SaleSummaryPrintOptions,
) {
  const e = escapeHtml;
  const columns = content.columns.filter((column) =>
    options.columns.includes(column.key),
  );
  if (!columns.length) throw new Error("Select at least one column to print.");
  const totalRows = Array.isArray(content.totals)
    ? content.totals
    : [content.totals];
  function renderTable(band: typeof columns, banded = false) {
    const cells = (row: Record<string, string>) =>
      band
        .map(
          (column) =>
            `<td${column.numeric ? ' class="number"' : ""}>${e(row[column.key] || "")}</td>`,
        )
        .join("");
    const heads = band
      .map(
        (column) =>
          `<th${column.numeric ? ' class="number"' : ""}>${e(column.label)}</th>`,
      )
      .join("");
    const rows = content.rows.length
      ? content.rows.map((row) => `<tr>${cells(row)}</tr>`).join("") +
        totalRows.map((row) => `<tr class="total">${cells(row)}</tr>`).join("")
      : `<tr><td class="empty" colspan="${band.length}">${e(content.empty)}</td></tr>`;
    const bandAttribute = banded ? ' class="banded-summary"' : "";
    return `<table${bandAttribute}><thead><tr>${heads}</tr></thead><tbody>${rows}</tbody></table>`;
  }
  let tables = "";
  if (content.columnBandSize && columns.length > content.columnBandSize) {
    const label = columns.find(({ key }) => key === "label");
    const values = columns.filter((column) => column !== label);
    const size = Math.max(1, content.columnBandSize - Number(Boolean(label)));
    for (let start = 0; start < values.length; start += size) {
      const band = values.slice(start, start + size);
      tables += renderTable(label ? [label, ...band] : band, true);
    }
  } else {
    tables = renderTable(columns, !!content.columnBandSize);
  }
  const header = options.header
    ? `<header><h1>${e(content.title)}</h1><p>${e(content.group)} · ${e(content.period)}</p></header>`
    : "";
  const filters =
    options.filters && content.filters.length
      ? `<dl class="filters">${content.filters.map((item) => `<div><dt>${e(item.label)}</dt><dd>${e(item.value)}</dd></div>`).join("")}</dl>`
      : "";
  const kpis = options.kpis
    ? `<section class="kpis">${content.kpis.map((item) => `<div><span>${e(item.label)}</span><strong>${e(item.value)}</strong></div>`).join("")}</section>`
    : "";
  const image = content.chartImage;
  const chart =
    options.chart && image && /^data:image\/(png|svg\+xml|jpeg)[;,]/.test(image)
      ? `<section class="chart"><h2>${e(content.chartTitle)}</h2><div class="chart-legend">${(content.chartLegend || []).map((item) => `<span><i style="background:${/^#[0-9a-f]{6}$/i.test(item.color) ? item.color : "#475569"}"></i>${e(item.label)}</span>`).join("")}</div><img alt="${e(content.chartTitle)}" src="${e(image)}"></section>`
      : "";
  const footer = options.footer
    ? `<footer><span class="footer-business"><strong>${e(content.footer.businessCode.label)}:</strong> ${e(content.footer.businessCode.value)}</span><span class="footer-page">${e(content.footer.pageLabel)} <span data-page-number>1</span>/<span data-page-total>1</span></span><span class="footer-printed">${e(content.footer.printed)}</span></footer>`
    : "";
  return `<!doctype html><html lang="${e(content.locale)}"><head><meta charset="utf-8"><meta name="referrer" content="no-referrer"><title>${e(content.title)}</title><style>
/*FONT_FACES*/
@page{size:A4 landscape;margin:0}
*{box-sizing:border-box}body{margin:0;color:#17212f;background:white;font:10pt InterVar,"eMenu Khmer",Arial,sans-serif;line-height:1.5}
header{margin-bottom:16px;break-inside:avoid;text-align:center}h1{font-size:20pt;margin:4px 0}h2{font-size:12pt;margin:0 0 8px}p{margin:4px 0}
.filters{display:flex;flex-wrap:wrap;gap:8px 24px;margin:0 0 16px}.filters div{max-width:100%;break-inside:avoid}.filters dt{display:inline;font-weight:600}.filters dt:after{content:': '}.filters dd{display:inline;margin:0;overflow-wrap:anywhere}
.kpis{display:grid;grid-template-columns:repeat(4,1fr);gap:8px;margin-bottom:16px;break-inside:avoid}.kpis div{border:1px solid #d7dee6;border-radius:6px;padding:8px 12px}.kpis span{display:block;font-size:9pt;color:#475569}.kpis strong{font-size:16pt}
.chart{break-inside:avoid;margin-bottom:18px}.chart img{display:block;width:100%;max-height:70mm;object-fit:contain}
footer{display:grid;grid-template-columns:minmax(0,1fr) 24mm minmax(0,1fr);align-items:start;gap:8px;margin-top:6px;padding-top:4px;border-top:1px solid #d7dee6;color:#64748b;font-size:8pt;line-height:1.2;break-inside:avoid}footer>span{min-width:0;overflow-wrap:anywhere}footer strong{font-weight:600;color:#475569}.footer-page{text-align:center;white-space:nowrap;font-variant-numeric:tabular-nums}.footer-printed{text-align:right}
.report-source{width:273mm}.report-page{width:297mm;height:210mm;padding:12mm 12mm 6mm;display:flex;flex-direction:column;break-after:page;background:white}.report-page:last-child{break-after:auto}.report-page-content{flex:1;min-height:0}.report-page footer{flex:none;margin-top:6px}.chart-legend{display:flex;flex-wrap:wrap;gap:4px 16px;margin-bottom:8px;font-size:8pt}.chart-legend span{display:inline-flex;align-items:center;gap:5px}.chart-legend i{display:inline-block;width:8px;height:8px;border-radius:50%}
table{width:100%;border-collapse:collapse;table-layout:auto;font-size:9pt}thead{display:table-header-group}tr{break-inside:avoid}th,td{border-bottom:1px solid #d7dee6;padding:7px 8px;text-align:left;vertical-align:top;overflow-wrap:anywhere}th{background:#f1f5f9;font-weight:600}.number{text-align:right;white-space:nowrap;font-variant-numeric:tabular-nums}.banded-summary th.number{white-space:normal}.banded-summary + .banded-summary{margin-top:12px}.total td{font-weight:700;border-top:2px solid #64748b;background:#f8fafc}.empty{text-align:center;padding:24px}
@media screen{body{padding:24px}.paginated-report{padding:0;background:#e2e8f0}.report-page{margin:0 auto 16px}}@media print{*{print-color-adjust:exact;-webkit-print-color-adjust:exact}.paginated-report{padding:0}}
</style></head><body><div class="report-source">${header}${filters}${kpis}${chart}${tables}</div>${footer}</body></html>`;
}
