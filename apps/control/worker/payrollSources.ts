import type {
  PayrollBranch,
  PayrollCommissionCode,
  PayrollCommissionSalesPage,
  PayrollCurrency,
  PayrollPayslip,
  PayrollRun,
} from "../../../shared/employeePayroll";
import { primaryToSecondary } from "./posApiCatalog";
import { conflict, sql } from "./posApiCore";

export const payslipTotals = `WITH components AS (
  SELECT p.id,l.component_code AS code,l.direction,
    coalesce(sum(CASE WHEN l.is_reduction=1 THEN -l.amount_minor ELSE l.amount_minor END),0) AS amount
  FROM payroll_payslip p LEFT JOIN payroll_payslip_line l ON l.business_id=p.business_id AND l.payslip_id=p.id
  WHERE p.business_id=?1 AND p.run_id=?2 GROUP BY p.id,l.component_code,l.direction
) SELECT id AS payslipId,
  sum(CASE WHEN direction='earning' THEN amount ELSE 0 END) AS gross,
  sum(CASE WHEN direction='deduction' THEN amount ELSE 0 END) AS deductions,
  max(CASE WHEN code='BASIC_SALARY' THEN 1 ELSE 0 END) AS hasBase,
  json_group_object(code,amount) FILTER(WHERE code IS NOT NULL) AS componentAmountsJson
  FROM components GROUP BY id`;

export type PayrollEmployee = {
  id: string;
  name: string;
  code: string;
  primaryBranchId: string;
  amountMinor: number | null;
  currency: PayrollCurrency;
  needsBase: number;
  branchesJson: string;
};

export function eligiblePayrollBranches(
  employee: PayrollEmployee,
): PayrollBranch[] {
  const assigned: PayrollBranch[] = JSON.parse(employee.branchesJson);
  const active = assigned.filter((branch) => branch.isActive);
  return active.length ? active : assigned;
}

// A transfer can move draft basic pay to the new primary branch, unless it has already been finalized for the month.
export const payrollBaseEligible = `e.allow_payroll_generation=1 AND (e.join_date IS NULL OR e.join_date<r.period_end)
  AND (e.status='active' OR (e.status='separated' AND coalesce(e.separation_date>=r.period_start,0)))
  AND (r.branch_id IS NULL OR (e.primary_branch_id=r.branch_id AND NOT EXISTS (
    SELECT 1 FROM payroll_run other JOIN payroll_payslip p ON p.business_id=other.business_id AND p.run_id=other.id
    JOIN payroll_payslip_line base ON base.business_id=p.business_id AND base.payslip_id=p.id AND base.source_key='base'
    WHERE other.business_id=r.business_id AND other.id<>r.id AND other.period_start=r.period_start
      AND other.finalized_at IS NOT NULL AND p.employee_id=e.id
  )))`;

export function payrollEmployees(
  db: D1Database,
  businessId: string,
  run: PayrollRun,
  employeeId: string | null = null,
) {
  return sql(
    db,
    `SELECT e.id,e.employee_name AS name,e.employee_code AS code,e.primary_branch_id AS primaryBranchId,
    e.basic_salary AS amountMinor,coalesce(e.basic_salary_currency,b.currency) AS currency,
    (${payrollBaseEligible}) AS needsBase,
    (SELECT json_group_array(json_object('id',br.id,'name',br.name,'isActive',br.is_active) ORDER BY br.name COLLATE NOCASE,br.id)
      FROM employee_branches a JOIN branches br ON br.business_id=a.business_id AND br.id=a.branch_id
      WHERE a.business_id=e.business_id AND a.employee_id=e.id) AS branchesJson
    FROM payroll_run r JOIN employee e ON e.business_id=r.business_id JOIN businesses b ON b.id=e.business_id
    WHERE r.business_id=?1 AND r.id=?2 AND e.allow_payroll_generation=1 AND (?3 IS NULL OR e.id=?3)`,
    businessId,
    run.id,
    employeeId,
  ).all<PayrollEmployee>();
}

export const commissionKey = (alias: string) =>
  `'pos/'||${alias}.sale_product_id||'/'||${alias}.employee_id||'/'||${alias}.rate_type`;
export function selectEligibleCommissions(scope: "payroll_run" | "forecast") {
  const forecastRun = scope === "forecast" ? "current.id AS runId," : "";
  return `SELECT ${forecastRun}${commissionKey("c")} AS sourceKey,c.employee_id AS employeeId,c.rate_type AS rateType,
  l.id AS saleLineId,s.id AS saleId,s.branch_id AS earningBranchId,br.name AS earningBranchName,
  c.rate_minor AS originalMinor,s.currency AS originalCurrency,s.secondary_exchange_rate AS exchangeRate,
  CASE c.rate_type WHEN 'standard_rate' THEN 'STANDARD_COMMISSION' ELSE 'OT_COMMISSION' END AS code
  FROM ${scope} current
  JOIN sales s ON s.business_id=current.business_id AND s.status='paid' AND s.reverses_sale_id IS NULL
  JOIN sale_products l ON l.sale_id=s.id AND l.status NOT IN ('void','cancelled')
  JOIN sale_product_commission c ON c.business_id=current.business_id AND c.sale_product_id=l.id
  JOIN employee e ON e.business_id=c.business_id AND e.id=c.employee_id AND e.allow_payroll_generation=1
  JOIN branches br ON br.business_id=s.business_id AND br.id=s.branch_id
  WHERE current.business_id=?1 ${scope === "payroll_run" ? "AND current.id=?2" : ""} AND s.settled_at<current.settlement_end
    AND (current.branch_id IS NULL OR (s.branch_id=current.branch_id AND c.branch_id=current.branch_id))
    AND (s.settled_at>=current.settlement_start OR EXISTS (
      SELECT 1 FROM payroll_run earlier WHERE earlier.business_id=current.business_id AND earlier.finalized_at IS NOT NULL
      AND (earlier.branch_id IS NULL OR earlier.branch_id=current.branch_id)
      AND earlier.period_start<current.period_start AND s.settled_at>=earlier.settlement_start AND s.settled_at<earlier.settlement_end
    ))
    AND NOT EXISTS (SELECT 1 FROM sales reversal WHERE reversal.business_id=s.business_id AND reversal.reverses_sale_id=s.id AND reversal.status='paid')
    AND NOT EXISTS (SELECT 1 FROM payroll_commission_claim issued
      WHERE issued.business_id=c.business_id AND issued.sale_product_id=c.sale_product_id
        AND issued.employee_id=c.employee_id AND issued.rate_type=c.rate_type AND issued.issued_at IS NOT NULL)`;
}

export const eligibleCommissionSelect =
  selectEligibleCommissions("payroll_run");

export type PayrollCommission = {
  sourceKey: string;
  employeeId: string;
  rateType: "standard_rate" | "ot_rate";
  saleLineId: string;
  saleId: string;
  earningBranchId: string;
  earningBranchName: string | null;
  originalMinor: number;
  originalCurrency: PayrollCurrency;
  exchangeRate: string;
  code: "STANDARD_COMMISSION" | "OT_COMMISSION";
};

export async function payslipCommissionDetails(
  db: D1Database,
  businessId: string,
  payslip: PayrollPayslip,
  code: PayrollCommissionCode,
  { page, limit, offset }: { page: number; limit: number; offset: number },
): Promise<PayrollCommissionSalesPage> {
  const joins = `FROM payroll_payslip_line t
    JOIN payroll_commission_claim claim ON claim.business_id=t.business_id AND claim.payslip_line_id=t.id
    LEFT JOIN sale_products l ON l.id=claim.sale_product_id AND l.sale_id=claim.sale_id
    LEFT JOIN sales s ON s.business_id=t.business_id AND s.id=l.sale_id
    LEFT JOIN sale_product_commission c ON c.business_id=s.business_id AND c.sale_product_id=l.id
      AND c.employee_id=claim.employee_id AND c.rate_type=claim.rate_type`;
  const scope = `WHERE t.business_id=?1 AND t.payslip_id=?2 AND t.component_code=?3 AND t.source='commission_total'`;
  const live = `(c.rate_minor IS NOT NULL AND s.currency IS NOT NULL AND s.secondary_exchange_rate IS NOT NULL)`;
  const bindings = [businessId, payslip.id, code] as const;
  type Sale = Omit<
    PayrollCommissionSalesPage["sales"][number],
    "amountMinor" | "isReduction" | "source"
  > &
    Pick<
      PayrollCommission,
      "originalMinor" | "originalCurrency" | "exchangeRate"
    > & { roomGroup: string | null };
  const [summary, rows] = await db.batch([
    sql(
      db,
      `SELECT count(*) FILTER (WHERE ${live}) AS total,
      coalesce(max(NOT ${live} OR c.rate_minor IS NOT claim.original_minor
        OR s.currency IS NOT claim.original_currency OR s.secondary_exchange_rate IS NOT claim.exchange_rate
        OR c.branch_id IS NOT claim.earning_branch_id),0) AS changed
      ${joins} ${scope}`,
      ...bindings,
    ),
    sql(
      db,
      `SELECT claim.id,t.component_code AS code,t.label,t.direction,
      NULL AS reason,l.id AS saleLineId,l.product_name AS serviceName,l.portion_name AS portionName,
      c.duration_min AS durationMin,s.id AS saleId,s.document_number AS saleDocumentNumber,
      s.business_date AS postingDate,coalesce(nullif(trim(s.table_label),''),nullif(trim(s.table_code),'')) AS room,
      (SELECT g.name FROM restaurant_tables table_record JOIN table_groups g
        ON g.business_id=table_record.business_id AND g.id=table_record.group_id
        WHERE table_record.id=s.table_id AND table_record.business_id=s.business_id AND table_record.branch_id=s.branch_id) AS roomGroup,
      c.branch_id AS earningBranchId,br.name AS earningBranchName,
      c.rate_minor AS originalMinor,s.currency AS originalCurrency,s.secondary_exchange_rate AS exchangeRate
      ${joins} LEFT JOIN branches br ON br.business_id=c.business_id AND br.id=c.branch_id
      ${scope} AND ${live}
      ORDER BY s.business_date ASC,s.settled_at DESC,claim.id LIMIT ?4 OFFSET ?5`,
      ...bindings,
      limit,
      offset,
    ),
  ]);
  const { total, changed } = summary.results[0] as {
    total: number;
    changed: number;
  };
  return {
    sales: (rows.results as Sale[]).map(({ room, roomGroup, ...row }) => ({
      ...row,
      room: [...new Set([roomGroup, room].filter(Boolean))].join(" · ") || null,
      amountMinor: commissionInPayrollCurrency(row, payslip.currency),
      isReduction: 0,
      source: "pos",
    })),
    page,
    pageSize: limit,
    total,
    changed: Boolean(changed),
    amountMinor: payslip.componentAmounts[code] ?? 0,
    currency: payslip.currency,
  };
}

export function payrollCommissions(
  db: D1Database,
  businessId: string,
  runId: string,
) {
  return sql(
    db,
    eligibleCommissionSelect,
    businessId,
    runId,
  ).all<PayrollCommission>();
}

export const pendingRefundSelect = `SELECT origin.id, reversal.id AS reversalId, prior.employee_id AS employeeId,
  origin.sale_product_id AS saleLineId,origin.sale_id AS saleId,origin.earning_branch_id AS earningBranchId,
  br.name AS earningBranchName,origin.original_minor AS originalMinor,
  origin.original_currency AS originalCurrency,origin.exchange_rate AS exchangeRate,
  origin.amount_minor AS paidMinor, prior.currency AS paidCurrency,'refund/'||(${commissionKey("origin")}) AS sourceKey
  FROM payroll_run current
  JOIN sales reversal ON reversal.business_id=current.business_id AND reversal.reverses_sale_id IS NOT NULL
    AND reversal.status='paid' AND reversal.settled_at<current.settlement_end
  JOIN payroll_commission_claim origin ON origin.business_id=current.business_id AND origin.sale_id=reversal.reverses_sale_id
    AND origin.issued_at IS NOT NULL AND origin.amount_minor>0
  JOIN payroll_payslip_line total ON total.business_id=origin.business_id AND total.id=origin.payslip_line_id
  JOIN payroll_payslip prior ON prior.business_id=total.business_id AND prior.id=total.payslip_id
  JOIN payroll_run earned ON earned.business_id=prior.business_id AND earned.id=prior.run_id
    AND earned.period_start<current.period_start AND earned.finalized_at IS NOT NULL
  JOIN employee e ON e.business_id=prior.business_id AND e.id=prior.employee_id AND e.allow_payroll_generation=1
  LEFT JOIN branches br ON br.business_id=prior.business_id AND br.id=origin.earning_branch_id
  WHERE current.business_id=?1 AND current.id=?2 AND current.finalized_at IS NULL AND current.cancelled_at IS NULL
    AND (current.branch_id IS NULL OR origin.earning_branch_id=current.branch_id)
    AND NOT EXISTS (SELECT 1 FROM payroll_payslip_line reviewed
      WHERE reviewed.business_id=current.business_id AND reviewed.source_key='refund/'||(${commissionKey("origin")}) AND
        (reviewed.claimed_at IS NOT NULL OR EXISTS (SELECT 1 FROM payroll_payslip draft
          WHERE draft.business_id=current.business_id AND draft.id=reviewed.payslip_id AND draft.run_id=current.id)))`;

export type PayrollRefund = Omit<
  PayrollCommission,
  "code" | "rateType" | "exchangeRate"
> & {
  id: string;
  reversalId: string;
  paidMinor: number;
  paidCurrency: PayrollCurrency;
  exchangeRate: string | null;
};

export function payrollRefunds(
  db: D1Database,
  businessId: string,
  runId: string,
  employeeId: string | null = null,
) {
  return sql(
    db,
    `SELECT * FROM (${pendingRefundSelect}) WHERE (?3 IS NULL OR employeeId=?3)`,
    businessId,
    runId,
    employeeId,
  ).all<PayrollRefund>();
}

export function commissionInPayrollCurrency(
  source: Pick<
    PayrollCommission,
    "originalMinor" | "originalCurrency" | "exchangeRate"
  >,
  currency: PayrollCurrency,
) {
  return source.originalCurrency === currency
    ? source.originalMinor
    : primaryToSecondary(
        source.originalMinor,
        source.originalCurrency,
        source.exchangeRate,
      );
}

export const refundInPayrollCurrency = (
  refund: PayrollRefund,
  currency: PayrollCurrency,
) => {
  if (currency === refund.paidCurrency) return refund.paidMinor;
  if (currency === refund.originalCurrency) return refund.originalMinor;
  if (!refund.exchangeRate)
    conflict("The original commission exchange rate is unavailable.");
  return primaryToSecondary(
    refund.originalMinor,
    refund.originalCurrency,
    refund.exchangeRate,
  );
};
