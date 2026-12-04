import { cachedReportResponse } from "./saleReportCache";
import {
  bodyOf,
  choice,
  conflict,
  invalid,
  PosError,
  respond,
  sql,
} from "./posApiCore";
import { businessRevenueGroups } from "./posRevenueGroups";
import {
  readSaleReportPeriod,
  saleReportScope,
  scanSaleReport,
} from "./saleReportSource";
import { createPivotAccumulator } from "./saleAnalyticsMath";
import {
  defaultPivotSort,
  emptyPivotExpansion,
  pivotMeasures,
  validatePivotLayout,
  type PivotExpansion,
  type PivotQuery,
  type PivotSort,
} from "../../../shared/saleAnalytics";

async function calculateSaleAnalytics(
  db: D1Database,
  request: Request,
  businessId: string,
) {
  const raw = await bodyOf(request),
    layout = validatePivotLayout(raw.layout);
  const params = new URLSearchParams();
  if (
    !raw.filters ||
    typeof raw.filters !== "object" ||
    Array.isArray(raw.filters)
  )
    invalid("Choose the report filters.");
  for (const [key, value] of Object.entries(
    raw.filters as Record<string, unknown>,
  ))
    if (typeof value === "string" && value) params.set(key, value);
  const { business, timezone, from, to, today } = await readSaleReportPeriod(
    db,
    params,
    businessId,
  );
  const scope = saleReportScope(params, businessId, from, to);
  const expansion = {
    ...emptyPivotExpansion(),
    ...((raw.expansion as Partial<PivotExpansion>) || {}),
  };
  for (const axis of ["rows", "columns"] as const)
    if (
      !Array.isArray(expansion[axis]) ||
      expansion[axis].length > 200 ||
      expansion[axis].some(
        (key) => typeof key !== "string" || key.length > 1024,
      )
    )
      invalid("Invalid expanded groups. Use Expand all for large hierarchies.");
  if (
    typeof expansion.allRows !== "boolean" ||
    typeof expansion.allColumns !== "boolean"
  )
    invalid("Invalid expansion settings.");
  const initialSort = defaultPivotSort(layout.rows);
  if (!layout.measures.includes(initialSort.measure))
    initialSort.measure = layout.measures[0];
  const sort = {
    ...initialSort,
    ...((raw.sort as Partial<PivotSort>) || {}),
  };
  choice(sort.target, "sort target", ["label", "total", "cell"] as const);
  choice(sort.measure, "sort measure", pivotMeasures);
  choice(sort.direction, "sort direction", ["asc", "desc"] as const);
  if (typeof sort.columnKey !== "string" || sort.columnKey.length > 1024)
    invalid("Invalid sort column.");
  const positive = (value: unknown, fallback: number) => {
    const n = Number(value ?? fallback);
    if (!Number.isSafeInteger(n) || n < 1) invalid("Invalid report page.");
    return n;
  };
  const rowPageSize = positive(raw.rowPageSize, 25),
    columnPageSize = positive(raw.columnPageSize, 6);
  if (
    ![10, 25, 50, 100].includes(rowPageSize) ||
    ![3, 6, 12].includes(columnPageSize)
  )
    invalid("Invalid report page size.");
  const output = choice(raw.output || "paged", "output", [
    "paged",
    "print",
    "export",
  ] as const);
  const query: PivotQuery = {
    filters: scope.filters,
    layout,
    expansion,
    sort,
    rowPage: positive(raw.rowPage, 1),
    columnPage: positive(raw.columnPage, 1),
    rowPageSize,
    columnPageSize,
    output,
    currentColumnsOnly: raw.currentColumnsOnly === true,
  };
  return cachedReportResponse(db, new URL(request.url), businessId, ["analytics", query, business.currency, timezone], async () => {
    const fingerprint = () =>
      sql(
        db,
        `SELECT COUNT(*) AS count,COALESCE(SUM(s.revision),0) AS revision,COALESCE(SUM(s.rowid),0) AS identities,MAX(s.updated_at) AS updated ${scope.joins} WHERE ${scope.clause}`,
        ...scope.values,
      ).first<{ count: number }>();
    const before = await fingerprint();
    if ((before?.count || 0) > 50000)
      invalid("This report exceeds 50,000 sales. Narrow the filters.");
    const revenue = await businessRevenueGroups(db, businessId),
      accumulator = createPivotAccumulator(
        query,
        business.currency,
        revenue.groups,
      );
    for await (const batch of scanSaleReport(db, scope))
      accumulator.accept(batch.sale, batch.lines);
    accumulator.prepare();
    for await (const batch of scanSaleReport(db, scope))
      accumulator.acceptCells(batch.sale, batch.lines);
    if (JSON.stringify(before) !== JSON.stringify(await fingerprint()))
      conflict(
        "REPORT_CHANGED",
        "Sales changed while the report was loading. Run it again.",
      );
    return respond({
      ...accumulator.finish(),
      meta: {
        filters: scope.filters,
        currency: business.currency,
        timezone,
        generated_at: new Date().toISOString(),
      },
    });
  }, to < today ? to : undefined);
}

export async function readSaleAnalytics(
  db: D1Database,
  request: Request,
  businessId: string,
) {
  try {
    return await calculateSaleAnalytics(db, request, businessId);
  } catch (error) {
    if (error instanceof PosError) throw error;
    invalid(
      error instanceof Error ? error.message : "Cannot calculate pivot report.",
    );
  }
}
