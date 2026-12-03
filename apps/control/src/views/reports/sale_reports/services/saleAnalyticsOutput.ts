import type {
  PivotMeasure,
  PivotReport,
  PivotValues,
} from "../../../../../../../shared/saleAnalytics";
import {
  createTableExport,
  type ExportCell,
} from "../../../../utils/tableExport";
import {
  pivotDisplayColumns,
  pivotHeaders,
  pivotNodeLabel,
  pivotValue,
} from "./saleAnalyticsPresentation";
import {
  saleSummaryPrintHtml,
  type SaleSummaryPrintContent,
  type SaleSummaryPrintOptions,
} from "./saleSummaryPrintHtml";
type Translate = (
  key: string,
  params?: Record<string, string | number>,
) => string;
const xml = (s: string) =>
  s
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g, "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
const colName = (n: number): string =>
  n < 26
    ? String.fromCharCode(65 + n)
    : colName(Math.floor(n / 26) - 1) + String.fromCharCode(65 + (n % 26));
export async function saleAnalyticsExcel(
  report: PivotReport,
  t: Translate,
  locale: string,
) {
  const columns = pivotDisplayColumns(report),
    measures = report.layout.measures;
  // Excel uses numeric subcolumns in both screen layouts, with the same hierarchy.
  const headers = pivotHeaders(
    { ...report, layout: { ...report.layout, mode: "subcolumns" } },
    t,
    locale,
  );
  const count = 1 + columns.length * measures.length;
  if (count > 16384)
    throw Error(
      "The pivot exceeds Excel's column limit. Narrow the column axis.",
    );
  const matrix: ExportCell[][] = headers.map(() => Array(count).fill(""));
  const occupied = new Set<string>(),
    merges: string[] = [];
  matrix[0][0] = report.layout.rows
    .map((d) =>
      t(
        ["quarter", "branch"].includes(d)
          ? "saleAnalytics.dimensions." + d
          : "saleSummary.groups." + d,
      ),
    )
    .join(" / ");
  if (headers.length > 1) merges.push(`A1:A${headers.length}`);
  for (let r = 0; r < headers.length; r++) {
    let c = 1;
    for (const h of headers[r]) {
      while (occupied.has(`${r}:${c}`)) c++;
      matrix[r][c] =
        h.label +
        (h.measure?.endsWith("_minor") ? ` (${report.meta.currency})` : "");
      if (h.span > 1 || h.rowSpan > 1)
        merges.push(
          `${colName(c)}${r + 1}:${colName(c + h.span - 1)}${r + h.rowSpan}`,
        );
      for (let y = r; y < r + h.rowSpan; y++)
        for (let x = c; x < c + h.span; x++) occupied.add(`${y}:${x}`);
      c += h.span;
    }
  }
  const values = (data: PivotValues | null | undefined) =>
    measures.map((m) =>
      data === null
        ? "—"
        : (data?.[m] || 0) /
          (m.endsWith("_minor") && report.meta.currency === "USD" ? 100 : 1),
    );
  const rows = report.rows.map((row) => [
    pivotNodeLabel(row, t, locale),
    ...columns.flatMap((c) =>
      values(c.key === "__total" ? row.totals : report.cells[row.key]?.[c.key]),
    ),
  ]);
  if (report.layout.columnTotals)
    rows.push([
      t("saleAnalytics.columnTotal"),
      ...columns.flatMap((c) =>
        values(c.key === "__total" ? report.summary : c.totals),
      ),
    ]);
  const base = await createTableExport("xlsx", matrix[0].map(String), [
    ...matrix.slice(1),
    ...rows,
  ]);
  const { default: JSZip } = await import("jszip"),
    zip = await JSZip.loadAsync(await base.arrayBuffer());
  let sheet = await zip.file("xl/worksheets/sheet1.xml")!.async("string");
  sheet = sheet
    .replace(
      '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>',
      `<pane xSplit="1" ySplit="${headers.length}" topLeftCell="B${headers.length + 1}" activePane="bottomRight" state="frozen"/>`,
    )
    .replace(/<autoFilter[^>]*\/>/, "");
  if (merges.length)
    sheet = sheet.replace(
      "</worksheet>",
      `<mergeCells count="${merges.length}">${merges.map((ref) => `<mergeCell ref="${ref}"/>`).join("")}</mergeCells></worksheet>`,
    );
  zip.file("xl/worksheets/sheet1.xml", sheet);
  const bytes = await zip.generateAsync({
    type: "uint8array",
    compression: "DEFLATE",
  });
  return new Blob([new Uint8Array(bytes)], {
    type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  });
}
export function saleAnalyticsPrintHtml(
  report: PivotReport,
  content: SaleSummaryPrintContent,
  options: SaleSummaryPrintOptions,
  t: Translate,
  locale: string,
) {
  const e = xml,
    measures = report.layout.measures,
    sub = report.layout.mode === "subcolumns",
    width = sub ? measures.length : 1;
  const bandSize = Math.max(1, Math.floor((sub ? 8 : 3) / width));
  const bands: string[] = [];
  for (
    let start = 0;
    start < Math.max(1, report.columns.length);
    start += bandSize
  ) {
    const view = {
      ...report,
      columns: report.columns.slice(start, start + bandSize),
    };
    const columns = pivotDisplayColumns(view),
      headers = pivotHeaders(view, t, locale),
      totalCols = columns.length * width;
    const vals = (data: PivotValues | null | undefined) =>
      sub
        ? measures
            .map(
              (m) =>
                `<td class="number">${e(pivotValue(data, m, report.meta.currency, locale))}</td>`,
            )
            .join("")
        : `<td class="number">${measures.map((m) => `<div class="stack"><span>${e(t("saleSummary.columns." + m))}</span><strong>${e(pivotValue(data, m, report.meta.currency, locale))}</strong></div>`).join("")}</td>`;
    const head = headers
      .map(
        (row, i) =>
          `<tr>${i === 0 ? `<th rowspan="${headers.length}">${e(content.group)}<br><small>${e(t("saleAnalytics.band", { from: start + 1, to: Math.min(start + bandSize, report.columns.length), total: report.columns.length }))}</small></th>` : ""}${row.map((h) => `<th colspan="${h.span}" rowspan="${h.rowSpan}" class="number">${e(h.label)}</th>`).join("")}</tr>`,
      )
      .join("");
    const body = report.rows
      .map(
        (row) =>
          `<tr${row.expanded ? ' class="total"' : ""}><td>${e(pivotNodeLabel(row, t, locale))}</td>${columns.map((c) => vals(c.key === "__total" ? row.totals : report.cells[row.key]?.[c.key])).join("")}</tr>`,
      )
      .join("");
    const totals = report.layout.columnTotals
      ? `<tr class="total"><td>${e(t("saleAnalytics.columnTotal"))}</td>${columns.map((c) => vals(c.key === "__total" ? report.summary : c.totals)).join("")}</tr>`
      : "";
    bands.push(
      `<table data-column-band="${start ? "next" : "first"}"><colgroup><col style="width:22%">${Array.from({ length: totalCols }, () => `<col style="width:${78 / Math.max(1, totalCols)}%">`).join("")}</colgroup><thead>${head}</thead><tbody>${body || `<tr><td colspan="${totalCols + 1}" class="empty">${e(content.empty)}</td></tr>`}${totals}</tbody></table>`,
    );
  }
  const base = saleSummaryPrintHtml(
    {
      ...content,
      columns: [{ key: "pivot", label: "", numeric: false }],
      rows: [],
      totals: {},
    },
    { ...options, columns: ["pivot"] },
  );
  return base
    .replace(/<table>.*?<\/table>/s, () => bands.join(""))
    .replace(
      "</style>",
      ".stack{display:flex;justify-content:space-between;gap:6px;font-size:8pt}.stack span{white-space:normal;color:#64748b}.stack strong{font-weight:500}th small{font-weight:400;color:#64748b}</style>",
    );
}
