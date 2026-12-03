import {
  isPivotTime,
  type PivotDimension,
  type PivotMeasure,
  type PivotNode,
  type PivotPart,
  type PivotReport,
  type PivotValues,
} from "../../../../../../../shared/saleAnalytics";
import { formatBusinessDate } from "../../../../utils/salesTable";
import { formatPosAmount } from "../../../../utils/currency";
type Translate = (
  key: string,
  params?: Record<string, string | number>,
) => string;
export const pivotDimensionLabel = (t: Translate, d: PivotDimension) =>
  t(
    ["quarter", "branch"].includes(d)
      ? "saleAnalytics.dimensions." + d
      : "saleSummary.groups." + d,
  );
export const pivotMeasureLabel = (t: Translate, m: PivotMeasure) =>
  t("saleSummary.columns." + m);
export function pivotPartLabel(part: PivotPart, t: Translate, locale: string) {
  if (part.id === "__adjustment") return t("saleSummary.adjustment");
  if (part.id === "__unknown")
    return t(
      part.dimension === "customer"
        ? "saleReports.walkIn"
        : "saleSummary.unassigned",
    );
  if (part.dimension === "date") return formatBusinessDate(part.id);
  if (part.dimension === "month")
    return /^\d{4}-/.test(part.id)
      ? part.id.slice(5) + "/" + part.id.slice(0, 4)
      : new Intl.DateTimeFormat(locale, {
          month: "short",
          timeZone: "UTC",
        }).format(new Date("2020-" + part.id + "-01T00:00:00Z"));
  if (part.dimension === "quarter")
    return part.id.replace(/^(\d{4})-(Q\d)$/, "$2/$1");
  return part.label || part.id;
}
export function pivotNodeLabel(
  node: PivotNode,
  t: Translate,
  locale: string,
  full = true,
) {
  if (node.key === "__total") return t("saleAnalytics.rowTotal");
  return (full ? node.path : [node.path.at(-1)!])
    .map((p) => pivotPartLabel(p, t, locale))
    .join(" › ");
}
export const pivotValue = (
  values: PivotValues | null | undefined,
  measure: PivotMeasure,
  currency: "USD" | "KHR",
  locale: string,
) =>
  values === null
    ? "—"
    : measure.endsWith("_minor")
      ? formatPosAmount(values?.[measure] || 0, currency)
      : new Intl.NumberFormat(locale, { maximumFractionDigits: 3 }).format(
          values?.[measure] || 0,
        );
export function pivotDisplayColumns(report: PivotReport): PivotNode[] {
  return [
    ...report.columns,
    ...(report.layout.rowTotals
      ? [
          {
            key: "__total",
            parent: null,
            path: [{ dimension: "branch" as const, id: "__total", label: "" }],
            level: 0,
            hasChildren: false,
            expanded: false,
            totals: report.summary,
          },
        ]
      : []),
  ];
}
export function pivotColumnWindow(
  report: PivotReport,
  t: Translate,
  locale: string,
) {
  const page = report.pagination.columns;
  const start = report.columns.length ? (page.page - 1) * page.pageSize + 1 : 0;
  return {
    start,
    end: start ? start + report.columns.length - 1 : 0,
    total: page.total,
    first: report.columns[0]
      ? pivotNodeLabel(report.columns[0], t, locale)
      : "",
    last: report.columns.length
      ? pivotNodeLabel(report.columns.at(-1)!, t, locale)
      : "",
    endDate:
      report.layout.columns.length === 1 && report.layout.columns[0] === "date"
        ? formatBusinessDate(report.meta.filters.to)
        : "",
    paged: page.pages > 1,
    isLastPage: page.page >= page.pages,
  };
}
export type PivotHeaderCell = {
  key: string;
  label: string;
  span: number;
  rowSpan: number;
  toggle?: string;
  column?: string;
  measure?: PivotMeasure;
};
export function pivotHeaders(
  report: PivotReport,
  t: Translate,
  locale: string,
): PivotHeaderCell[][] {
  const columns = pivotDisplayColumns(report),
    depth = Math.max(1, ...columns.map((c) => c.path.length)),
    width =
      report.layout.mode === "subcolumns" ? report.layout.measures.length : 1;
  const rows: PivotHeaderCell[][] = Array.from({ length: depth }, () => []);
  for (let index = 0; index < columns.length;) {
    const col = columns[index];
    if (col.level === 1) {
      let end = index + 1;
      while (end < columns.length && columns[end].parent === col.parent) end++;
      const parent = report.columnParents.find((p) => p.key === col.parent)!;
      rows[0].push({
        key: parent.key,
        label: pivotNodeLabel(parent, t, locale),
        span: (end - index) * width,
        rowSpan: 1,
        toggle: parent.key,
      });
      for (let i = index; i < end; i++)
        rows[1].push({
          key: columns[i].key,
          label: pivotNodeLabel(columns[i], t, locale, false),
          span: width,
          rowSpan: 1,
          column: columns[i].key,
        });
      index = end;
    } else {
      rows[0].push({
        key: col.key,
        label: pivotNodeLabel(col, t, locale),
        span: width,
        rowSpan: depth,
        toggle: col.hasChildren ? col.key : undefined,
        column: col.key,
      });
      index++;
    }
  }
  if (report.layout.mode === "subcolumns")
    rows.push(
      columns.flatMap((col) =>
        report.layout.measures.map((measure) => ({
          key: col.key + measure,
          label: pivotMeasureLabel(t, measure),
          span: 1,
          rowSpan: 1,
          column: col.key,
          measure,
        })),
      ),
    );
  return rows;
}
export function pivotChartView(
  report: PivotReport,
  axis: "auto" | "rows" | "columns",
  measure: PivotMeasure,
  selected: string[],
  t: Translate,
  locale: string,
) {
  const rtime = report.layout.rows.some(isPivotTime),
    ctime = report.layout.columns.some(isPivotTime);
  const rowComparison =
    report.layout.rows.some((d) => d === "month" || d === "quarter") &&
    report.layout.columns.includes("year");
  const columnComparison =
    report.layout.columns.some((d) => d === "month" || d === "quarter") &&
    report.layout.rows.includes("year");
  const x =
    axis === "auto"
      ? rowComparison
        ? "rows"
        : columnComparison
          ? "columns"
          : ctime && !rtime
            ? "columns"
            : "rows"
      : axis;
  const points = (x === "rows" ? report.rows : report.columns).filter(
    (n) => !n.expanded,
  );
  const available = (x === "rows" ? report.columns : report.rows).filter(
    (n) => !n.expanded,
  );
  const chosen = available.filter((n) => selected.includes(n.key)).slice(0, 5);
  const series = (chosen.length ? chosen : available.slice(0, 5)).map(
    (n, i) => ({
      key: "s" + i,
      id: n.key,
      label: pivotNodeLabel(n, t, locale),
      color: ["#0f766e", "#2563eb", "#7c3aed", "#d97706", "#e11d48"][i],
    }),
  );
  const rows: ({ label: string; period: string; value: number } & Record<
    string,
    string | number | null
  >)[] = points.map((n) => ({
    label: pivotNodeLabel(n, t, locale),
    period: pivotNodeLabel(n, t, locale),
    value: 0,
    ...Object.fromEntries(
      series.map((s) => {
        const value =
          x === "rows"
            ? report.cells[n.key]?.[s.id]
            : report.cells[s.id]?.[n.key];
        return [s.key, value === null ? null : value?.[measure] || 0];
      }),
    ),
  }));
  return {
    axis: x,
    rows,
    series,
    available: available.map((n) => ({
      value: n.key,
      label: pivotNodeLabel(n, t, locale),
    })),
  };
}
