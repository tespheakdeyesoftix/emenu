import type { PayrollBranch } from "../../../shared/employeePayroll";
import {
  payrollSummaryGroups,
  payrollSummarySortKeys,
  payrollSummaryStatuses,
  validPayrollSummaryRange,
  type PayrollSummaryFilters,
  type PayrollSummaryOptions,
  type PayrollSummaryResult,
  type PayrollSummaryRow,
  type PayrollSummaryTotals,
} from "../../../shared/payrollSummaryReport";
import type { AttendanceActor } from "./attendanceAccess";
import { payrollSummarySql } from "./payrollSummaryQuery";
import { readPayrollComponents } from "./payrollComponents";
import { payrollBranchAccess } from "./payrollWorkflow";
import {
  choice,
  invalid,
  pagination,
  recordId,
  respond,
  sql,
} from "./posApiCore";

type ReportSection = "row" | "count" | "total" | "chart";

export async function readPayrollSummaryOptions(
  db: D1Database,
  actor: AttendanceActor,
) {
  const [branches, components] = await Promise.all([
    sql(
      db,
      `
    SELECT b.id,b.name,b.is_active AS isActive FROM branches b
    WHERE b.business_id=?1 AND ${payrollBranchAccess("b.business_id", "b.id", "?2")}
      AND (b.is_active=1 OR EXISTS (
        SELECT 1 FROM payroll_payslip p JOIN payroll_run r ON r.business_id=p.business_id AND r.id=p.run_id
        WHERE p.business_id=b.business_id AND p.branch_id=b.id AND r.cancelled_at IS NULL
          AND ${payrollBranchAccess("r.business_id", "r.branch_id", "?2")}
      ))
    ORDER BY b.name COLLATE NOCASE,b.id`,
      actor.businessId,
      actor.userId,
    ).all<PayrollBranch>(),
    readPayrollComponents(db, actor.businessId),
  ]);
  return respond({
    branches: branches.results,
    components,
  } satisfies PayrollSummaryOptions);
}

export async function readPayrollSummary(
  db: D1Database,
  actor: AttendanceActor,
  url: URL,
) {
  const params = url.searchParams;
  const from = params.get("from") || "";
  const to = params.get("to") || "";
  if (!validPayrollSummaryRange(from, to))
    invalid("Invalid payroll report date range.");
  const branchId = params.get("branchId") || "";
  const status = params.get("status") || "";
  const filters: PayrollSummaryFilters = {
    from,
    to,
    branchId: branchId ? recordId(branchId, "payroll branch") : "",
    status: status
      ? choice(status, "payroll status", payrollSummaryStatuses)
      : "",
    employee: (params.get("employee") || "").trim().slice(0, 120),
  };
  const group = choice(
    params.get("group") || "period",
    "payroll grouping",
    payrollSummaryGroups,
  );
  const by = choice(
    params.get("sort_by") || "label",
    "payroll report sort",
    payrollSummarySortKeys,
  );
  const direction = choice(params.get("sort_dir") || "desc", "sort direction", [
    "asc",
    "desc",
  ] as const);
  const { limit, page } = pagination(url);
  const output = choice(params.get("output") || "paged", "report output", [
    "paged",
    "export",
    "print",
  ] as const);
  const showAttendance = params.get("attendance") === "1";
  const showComponents = params.get("components") === "1";
  const paged = output === "paged";
  const result = await sql(
    db,
    payrollSummarySql(
      group,
      { by, direction },
      {
        paged,
        filterBranch: Boolean(filters.branchId),
        includeAttendance: showAttendance,
        includeComponents: showComponents,
      },
    ),
    actor.businessId,
    actor.userId,
    from,
    to,
    filters.branchId,
    filters.status,
    filters.employee,
    ...(paged ? [limit, page] : []),
  ).all<{ section: ReportSection; payload: string }>();
  const rows: PayrollSummaryRow[] = [];
  const totals: PayrollSummaryTotals[] = [];
  const chart: PayrollSummaryResult["chart"] = [];
  let total = 0;
  for (const { section, payload } of result.results) {
    const data = JSON.parse(payload);
    switch (section) {
      case "row":
        rows.push(data as PayrollSummaryRow);
        break;
      case "total":
        totals.push(data as PayrollSummaryTotals);
        break;
      case "chart":
        chart.push(data as PayrollSummaryResult["chart"][number]);
        break;
      case "count":
        total = (data as { total: number }).total;
        break;
    }
  }
  const pageSize = paged ? limit : Math.max(1, total);
  const pages = Math.max(1, Math.ceil(total / pageSize));
  return respond({
    filters,
    group,
    sort: { by, direction },
    pagination: {
      page: paged ? Math.min(page, pages) : 1,
      pages,
      total,
      page_size: pageSize,
    },
    rows,
    totals,
    chart,
    timezone: actor.timezone,
    generatedAt: new Date().toISOString(),
  } satisfies PayrollSummaryResult);
}
