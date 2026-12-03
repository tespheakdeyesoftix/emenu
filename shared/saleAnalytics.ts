import {
  saleSummaryGroups,
  type SaleSummaryFilters,
  type SaleSummaryMetrics,
} from "./saleSummaryReport";

export const pivotDimensions = [
  ...saleSummaryGroups,
  "quarter",
  "branch",
] as const;
export type PivotDimension = (typeof pivotDimensions)[number];
export const pivotMeasures = [
  "bills",
  "quantity",
  "guest_cover",
  "gross_minor",
  "discount_minor",
  "tax_minor",
  "total_minor",
] as const;
export type PivotMeasure = (typeof pivotMeasures)[number];
export type PivotValues = Pick<SaleSummaryMetrics, PivotMeasure>;
export type PivotLayout = {
  rows: PivotDimension[];
  columns: PivotDimension[];
  measures: PivotMeasure[];
  mode: "subcolumns" | "stacked";
  rowTotals: boolean;
  columnTotals: boolean;
};
export type PivotExpansion = {
  rows: string[];
  columns: string[];
  allRows: boolean;
  allColumns: boolean;
};
export type PivotSort = {
  target: "label" | "total" | "cell";
  measure: PivotMeasure;
  columnKey: string;
  direction: "asc" | "desc";
};
export type PivotPart = {
  dimension: PivotDimension;
  id: string;
  label: string;
};
export type PivotNode = {
  key: string;
  parent: string | null;
  path: PivotPart[];
  level: number;
  hasChildren: boolean;
  expanded: boolean;
  totals: PivotValues;
};
export type PivotQuery = {
  filters: SaleSummaryFilters;
  layout: PivotLayout;
  expansion: PivotExpansion;
  sort: PivotSort;
  rowPage: number;
  columnPage: number;
  rowPageSize: number;
  columnPageSize: number;
  output?: "paged" | "print" | "export";
  currentColumnsOnly?: boolean;
};
export type PivotPage = {
  page: number;
  pageSize: number;
  total: number;
  pages: number;
};
export type PivotReport = {
  meta: {
    filters: SaleSummaryFilters;
    currency: "USD" | "KHR";
    timezone: string;
    generated_at: string;
  };
  layout: PivotLayout;
  expansion: PivotExpansion;
  sort: PivotSort;
  rows: PivotNode[];
  columns: PivotNode[];
  columnParents: PivotNode[];
  cells: Record<string, Record<string, PivotValues | null>>;
  summary: PivotValues;
  pagination: { rows: PivotPage; columns: PivotPage };
};
export const emptyPivotValues = (): PivotValues => ({
  bills: 0,
  quantity: 0,
  guest_cover: 0,
  gross_minor: 0,
  discount_minor: 0,
  tax_minor: 0,
  total_minor: 0,
});
export const defaultPivotLayout = (): PivotLayout => ({
  rows: ["category"],
  columns: ["date"],
  measures: ["total_minor"],
  mode: "subcolumns",
  rowTotals: true,
  columnTotals: true,
});
export const emptyPivotExpansion = (): PivotExpansion => ({
  rows: [],
  columns: [],
  allRows: false,
  allColumns: false,
});
export const defaultPivotSort = (
  rows: readonly PivotDimension[],
): PivotSort => ({
  target: isPivotTime(rows[0]) ? "label" : "total",
  measure: "total_minor",
  columnKey: "",
  direction: isPivotTime(rows[0]) ? "asc" : "desc",
});
export const isPivotTime = (dimension: string) =>
  ["date", "month", "quarter", "year"].includes(dimension);
export const pivotKey = (path: readonly PivotPart[]) =>
  JSON.stringify(path.map(({ dimension, id }) => [dimension, id]));

export function validatePivotLayout(value: unknown): PivotLayout {
  const raw = value as Partial<PivotLayout> | null;
  if (!raw || typeof raw !== "object")
    throw Error("Select the pivot rows, columns and values.");
  const axis = (values: unknown): PivotDimension[] => {
    if (
      !Array.isArray(values) ||
      values.length < 1 ||
      values.length > 2 ||
      values.some((v) => !pivotDimensions.includes(v))
    )
      throw Error("Choose one or two valid dimensions on each axis.");
    const times = values
      .filter(isPivotTime)
      .map((v) => ["year", "quarter", "month", "date"].indexOf(v));
    if (times.length === 2 && times[0] >= times[1])
      throw Error("Place calendar levels in Year, Quarter, Month, Date order.");
    return [...values];
  };
  const rows = axis(raw.rows),
    columns = axis(raw.columns);
  if (new Set([...rows, ...columns]).size !== rows.length + columns.length)
    throw Error("Use each dimension once across the two axes.");
  if (raw.mode !== "subcolumns" && raw.mode !== "stacked")
    throw Error("Choose Subcolumns or Stacked cells.");
  if (
    !Array.isArray(raw.measures) ||
    !raw.measures.length ||
    raw.measures.some((v) => !pivotMeasures.includes(v)) ||
    new Set(raw.measures).size !== raw.measures.length
  )
    throw Error("Select at least one valid value.");
  if (raw.mode === "subcolumns" && raw.measures.length > 3)
    throw Error(
      "Subcolumns allow up to three values. Deselect values or choose Stacked cells.",
    );
  return {
    rows,
    columns,
    mode: raw.mode,
    measures: pivotMeasures.filter((v) => raw.measures!.includes(v)),
    rowTotals: raw.rowTotals !== false,
    columnTotals: raw.columnTotals !== false,
  };
}

export function pivotTimePart(
  date: string,
  dimension: PivotDimension,
  opposite: readonly PivotDimension[],
): PivotPart {
  const year = date.slice(0, 4),
    month = date.slice(5, 7),
    quarter = String(Math.ceil(Number(month) / 3));
  const comparison = opposite.includes("year");
  const id =
    dimension === "year"
      ? year
      : dimension === "quarter"
        ? comparison
          ? "Q" + quarter
          : year + "-Q" + quarter
        : dimension === "month"
          ? comparison
            ? month
            : date.slice(0, 7)
          : date;
  return { dimension, id, label: id };
}

export function pivotCalendar(layout: PivotLayout, from: string, to: string) {
  const dates: string[] = [];
  for (
    let instant = Date.parse(from);
    instant <= Date.parse(to);
    instant += 86400000
  )
    dates.push(new Date(instant).toISOString().slice(0, 10));
  const parts = (date: string) => [
    ...layout.rows
      .filter(isPivotTime)
      .map((d) => pivotTimePart(date, d, layout.columns)),
    ...layout.columns
      .filter(isPivotTime)
      .map((d) => pivotTimePart(date, d, layout.rows)),
  ];
  const cache = new Map<string, Set<string>>();
  const possible = (path: readonly PivotPart[]) => {
    const temporal = path
      .filter((p) => isPivotTime(p.dimension))
      .sort((a, b) => a.dimension.localeCompare(b.dimension));
    const mask = temporal.map((p) => p.dimension).join(",");
    if (!cache.has(mask))
      cache.set(
        mask,
        new Set(
          dates.map((date) => {
            const all = parts(date);
            return JSON.stringify(
              temporal.map(
                (p) => all.find((v) => v.dimension === p.dimension)!.id,
              ),
            );
          }),
        ),
      );
    return cache.get(mask)!.has(JSON.stringify(temporal.map((p) => p.id)));
  };
  const periods = (
    dimension: PivotDimension,
    opposite: readonly PivotDimension[],
    parent: readonly PivotPart[] = [],
  ) => {
    const values = new Map<string, PivotPart>();
    for (const date of dates) {
      const all = parts(date);
      if (
        parent
          .filter((p) => isPivotTime(p.dimension))
          .some(
            (p) => all.find((v) => v.dimension === p.dimension)?.id !== p.id,
          )
      )
        continue;
      const part = pivotTimePart(date, dimension, opposite);
      values.set(part.id, part);
    }
    return [...values.values()].sort((a, b) => a.id.localeCompare(b.id));
  };
  return { possible, periods };
}
