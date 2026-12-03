import {
  emptyPivotValues,
  isPivotTime,
  pivotCalendar,
  pivotKey,
  pivotMeasures,
  pivotTimePart,
  type PivotDimension,
  type PivotNode,
  type PivotPart,
  type PivotQuery,
  type PivotReport,
  type PivotValues,
} from "../../../shared/saleAnalytics";
import {
  createSummaryAccumulator,
  type SummaryFact,
  type SummarySale,
} from "./saleSummaryMath";
import type { ReportSale, ReportLine } from "./saleReports";

function add(target: PivotValues, value: PivotValues) {
  for (const key of pivotMeasures) {
    target[key] += value[key];
    if (key === "quantity") target[key] = Math.round(target[key] * 1000) / 1000;
    else if (!Number.isSafeInteger(target[key]))
      throw Error(
        "Report exceeds the safe monetary limit. Narrow the filters.",
      );
  }
}
export function createPivotAccumulator(
  query: PivotQuery,
  currency: "USD" | "KHR",
  revenueGroups: { id: string; name: string }[],
) {
  const { layout, filters, sort, expansion } = query;
  const rowNodes = new Map<string, PivotNode>(),
    columnNodes = new Map<string, PivotNode>(),
    sortValues = new Map<string, PivotValues>();
  const calendar = pivotCalendar(layout, filters.from, filters.to);
  let result: Omit<PivotReport, "meta">;
  let rowKeys = new Set<string>(),
    columnKeys = new Set<string>();
  const part = (
    sale: SummarySale,
    fact: SummaryFact,
    dimension: PivotDimension,
    opposite: PivotDimension[],
  ): PivotPart => {
    if (isPivotTime(dimension))
      return pivotTimePart(sale.business_date, dimension, opposite);
    const line = fact.line;
    const item: Record<
      string,
      [string | null | undefined, string | null | undefined]
    > = {
      category: [line?.category_id, line?.category_name],
      product: [line?.product_id, line?.product_name],
      revenue_group: [
        line?.revenue_group,
        revenueGroups.find((g) => g.id === line?.revenue_group)?.name ||
          line?.revenue_group,
      ],
      branch: [
        (sale as ReportSale).branch_id,
        (sale as ReportSale).branch_name,
      ],
      pos_profile: [sale.profile_id, sale.profile_name],
      cashier: [sale.settled_by, sale.cashier_name],
      customer: [sale.customer_id, sale.customer_name],
      delivery_company: [sale.delivery_company, sale.delivery_company_name],
      sale_type: [sale.sale_type, sale.sale_type_name],
      table: [sale.table_id, sale.table_name],
      table_group: [sale.table_group_id, sale.table_group_name],
    };
    const [id, label] = item[dimension];
    const adjustment =
      !line && ["product", "category", "revenue_group"].includes(dimension);
    return {
      dimension,
      id: id || (adjustment ? "__adjustment" : "__unknown"),
      label: label || "",
    };
  };
  const paths = (
    sale: SummarySale,
    fact: SummaryFact,
    dimensions: PivotDimension[],
    opposite: PivotDimension[],
  ) => {
    const parts = dimensions.map((d) => part(sale, fact, d, opposite));
    return parts.map((_, index) => parts.slice(0, index + 1));
  };
  function node(map: Map<string, PivotNode>, path: PivotPart[]) {
    const key = pivotKey(path);
    if (!map.has(key)) {
      if (map.size >= 50000)
        throw Error(
          "Too many pivot groups. Narrow the filters or reduce nesting.",
        );
      map.set(key, {
        key,
        parent: path.length > 1 ? pivotKey(path.slice(0, -1)) : null,
        path,
        level: path.length - 1,
        hasChildren: false,
        expanded: false,
        totals: emptyPivotValues(),
      });
    }
    return map.get(key)!;
  }
  function discover(
    sale: SummarySale,
    facts: SummaryFact[],
    bills: number,
    covers: number,
  ) {
    const touchedRows = new Set<string>(),
      touchedColumns = new Set<string>(),
      touchedSort = new Set<string>();
    for (const fact of facts) {
      const rows = paths(sale, fact, layout.rows, layout.columns),
        cols = paths(sale, fact, layout.columns, layout.rows);
      for (const path of rows) {
        const n = node(rowNodes, path);
        add(n.totals, fact.metrics);
        touchedRows.add(n.key);
      }
      for (const path of cols) {
        const n = node(columnNodes, path);
        add(n.totals, fact.metrics);
        touchedColumns.add(n.key);
      }
      if (
        sort.target === "cell" &&
        cols.some((p) => pivotKey(p) === sort.columnKey)
      )
        for (const path of rows) {
          const key = pivotKey(path),
            values = sortValues.get(key) || emptyPivotValues();
          add(values, fact.metrics);
          sortValues.set(key, values);
          touchedSort.add(key);
        }
    }
    for (const [map, keys] of [
      [rowNodes, touchedRows],
      [columnNodes, touchedColumns],
    ] as const)
      for (const key of keys)
        add(map.get(key)!.totals, {
          ...emptyPivotValues(),
          bills,
          guest_cover: covers,
        });
    for (const key of touchedSort)
      add(sortValues.get(key)!, {
        ...emptyPivotValues(),
        bills,
        guest_cover: covers,
      });
  }
  function cells(
    sale: SummarySale,
    facts: SummaryFact[],
    bills: number,
    covers: number,
  ) {
    const touched = new Map<string, Set<string>>();
    for (const fact of facts) {
      const rows = paths(sale, fact, layout.rows, layout.columns)
        .map(pivotKey)
        .filter((k) => rowKeys.has(k));
      const cols = paths(sale, fact, layout.columns, layout.rows)
        .map(pivotKey)
        .filter((k) => columnKeys.has(k));
      for (const row of rows)
        for (const col of cols) {
          const target = (result.cells[row] ||= {});
          add((target[col] ||= emptyPivotValues()), fact.metrics);
          const set = touched.get(row) || new Set<string>();
          set.add(col);
          touched.set(row, set);
        }
    }
    for (const [row, cols] of touched)
      for (const col of cols)
        add(result.cells[row][col]!, {
          ...emptyPivotValues(),
          bills,
          guest_cover: covers,
        });
  }
  const first = createSummaryAccumulator(
    "date",
    currency,
    revenueGroups,
    filters.revenue_group,
    discover,
  );
  const second = createSummaryAccumulator(
    "date",
    currency,
    revenueGroups,
    filters.revenue_group,
    cells,
  );
  function axis(
    map: Map<string, PivotNode>,
    dimensions: PivotDimension[],
    opposite: PivotDimension[],
    isRow: boolean,
  ) {
    if (isPivotTime(dimensions[0]))
      for (const p of calendar.periods(dimensions[0], opposite)) node(map, [p]);
    const roots = [...map.values()].filter((n) => !n.parent),
      children = new Map<string, PivotNode[]>();
    for (const n of map.values())
      if (n.parent) {
        const list = children.get(n.parent) || [];
        list.push(n);
        children.set(n.parent, list);
      }
    const compare = (a: PivotNode, b: PivotNode) => {
      let difference: number;
      if (isRow && sort.target !== "label")
        difference =
          (sort.target === "cell"
            ? sortValues.get(a.key)?.[sort.measure] || 0
            : a.totals[sort.measure]) -
          (sort.target === "cell"
            ? sortValues.get(b.key)?.[sort.measure] || 0
            : b.totals[sort.measure]);
      else {
        const pa = a.path.at(-1)!,
          pb = b.path.at(-1)!;
        difference = (
          isPivotTime(pa.dimension) ? pa.id : pa.label || pa.id
        ).localeCompare(isPivotTime(pb.dimension) ? pb.id : pb.label || pb.id);
      }
      return (
        difference * (isRow && sort.direction === "desc" ? -1 : 1) ||
        a.key.localeCompare(b.key)
      );
    };
    const flat: PivotNode[] = [];
    for (const root of roots.sort(compare)) {
      const childTime = dimensions.length === 2 && isPivotTime(dimensions[1]);
      const overrides = (isRow ? expansion.rows : expansion.columns).includes(
        root.key,
      );
      const expanded = (isRow ? expansion.allRows : expansion.allColumns)
        ? !overrides
        : overrides;
      root.hasChildren =
        dimensions.length === 2 &&
        (childTime || (children.get(root.key)?.length || 0) > 0);
      root.expanded = root.hasChildren && expanded;
      if (isRow || !root.expanded) flat.push(root);
      if (root.expanded) {
        const list = childTime
          ? calendar
              .periods(dimensions[1], opposite, root.path)
              .map((p) => node(map, [...root.path, p]))
          : children.get(root.key) || [];
        flat.push(...list.sort(compare));
      }
      if (flat.length > 50000)
        throw Error(
          "Too many expanded groups. Collapse groups or narrow the date range.",
        );
    }
    return { flat, roots };
  }
  function prepare() {
    const cols = axis(columnNodes, layout.columns, layout.rows, false);
    if (sort.target === "cell" && !columnNodes.has(sort.columnKey)) {
      sort.target = "total";
      sort.columnKey = "";
    }
    const rows = axis(rowNodes, layout.rows, layout.columns, true);
    const page = (total: number, size: number, value: number) => ({
      page: Math.min(value, Math.max(1, Math.ceil(total / size))),
      pageSize: size,
      total,
      pages: Math.max(1, Math.ceil(total / size)),
    });
    const rp = page(rows.flat.length, query.rowPageSize, query.rowPage),
      cp = page(cols.flat.length, query.columnPageSize, query.columnPage);
    const full = query.output === "print" || query.output === "export";
    const selectedRows = full
      ? rows.flat
      : rows.flat.slice((rp.page - 1) * rp.pageSize, rp.page * rp.pageSize);
    const selectedCols =
      full && !query.currentColumnsOnly
        ? cols.flat
        : cols.flat.slice((cp.page - 1) * cp.pageSize, cp.page * cp.pageSize);
    if (
      full &&
      (selectedRows.length > 10000 ||
        (selectedRows.length + 1) *
          (selectedCols.length + 1) *
          layout.measures.length >
          100000)
    )
      throw Error(
        "Print/export is limited to 10,000 rows and 100,000 values. Narrow the filters, collapse groups or print the current column window.",
      );
    result = {
      layout,
      expansion,
      sort,
      rows: selectedRows,
      columns: selectedCols,
      columnParents: cols.roots.filter((root) =>
        selectedCols.some((c) => c.parent === root.key),
      ),
      cells: {},
      summary: first.finish().summary,
      pagination: { rows: rp, columns: cp },
    };
    rowKeys = new Set(selectedRows.map((n) => n.key));
    columnKeys = new Set(selectedCols.map((n) => n.key));
    return result;
  }
  function finish() {
    for (const row of result.rows) {
      const values = (result.cells[row.key] ||= {});
      for (const col of result.columns)
        if (!calendar.possible([...row.path, ...col.path]))
          values[col.key] = null;
        else values[col.key] ||= emptyPivotValues();
    }
    return result;
  }
  return {
    accept: (sale: ReportSale, lines: ReportLine[]) =>
      first.accept(sale, lines),
    prepare,
    acceptCells: (sale: ReportSale, lines: ReportLine[]) =>
      second.accept(sale, lines),
    finish,
  };
}
