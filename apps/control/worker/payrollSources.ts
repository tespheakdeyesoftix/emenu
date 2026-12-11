import type {
  PayrollBranch,
  PayrollCurrency,
  PayrollPayslipDetail,
  PayrollRun,
} from "../../../shared/employeePayroll";
import { primaryToSecondary } from "./posApiCatalog";
import { sql } from "./posApiCore";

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

const commissionKey =
  "'pos/'||c.sale_product_id||'/'||c.employee_id||'/'||c.rate_type";
const claimedCommissionKeys = `SELECT ref.value->>'sourceKey'
  FROM payroll_run r JOIN payroll_payslip p ON p.business_id=r.business_id AND p.run_id=r.id
  JOIN payroll_payslip_line t ON t.business_id=p.business_id AND t.payslip_id=p.id AND t.source='commission_total'
  JOIN json_each(t.commission_refs_json) ref
  WHERE r.business_id=?1 AND r.finalized_at IS NOT NULL AND ref.value->>'sourceKey' IS NOT NULL`;
export function selectEligibleCommissions(scope: "payroll_run" | "forecast") {
  return `SELECT ${commissionKey} AS sourceKey,c.employee_id AS employeeId,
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
    AND (${commissionKey}) NOT IN (${claimedCommissionKeys})`;
}

export const eligibleCommissionSelect = selectEligibleCommissions("payroll_run");

export type PayrollCommission = {
  sourceKey: string;
  employeeId: string;
  saleLineId: string;
  saleId: string;
  earningBranchId: string;
  earningBranchName: string | null;
  originalMinor: number;
  originalCurrency: PayrollCurrency;
  exchangeRate: string;
  code: "STANDARD_COMMISSION" | "OT_COMMISSION";
};

export type PayrollCommissionReference = {
  [
    Key in keyof Omit<
      PayrollCommission,
      "employeeId" | "code" | "earningBranchName"
    >
  ]: PayrollCommission[Key] | null;
} & { id: string; amountMinor: number; reason: string | null };

export async function payslipCommissionDetails(
  db: D1Database,
  businessId: string,
  payslipId: string,
  currency: PayrollCurrency,
) {
  const { results } = await sql(
    db,
    `SELECT ref.value->>'id' AS id,t.component_code AS code,t.label,t.direction,
    NULL AS reason,l.id AS saleLineId,l.product_name AS serviceName,s.id AS saleId,s.document_number AS saleDocumentNumber,
    c.branch_id AS earningBranchId,br.name AS earningBranchName,
    c.rate_minor AS originalMinor,s.currency AS originalCurrency,s.secondary_exchange_rate AS exchangeRate,
    ref.value->>'originalMinor' AS savedAmount,ref.value->>'originalCurrency' AS savedCurrency,
    ref.value->>'exchangeRate' AS savedRate,ref.value->>'earningBranchId' AS savedBranch
    FROM payroll_payslip_line t JOIN payroll_payslip p ON p.business_id=t.business_id AND p.id=t.payslip_id
    JOIN json_each(t.commission_refs_json) ref
    LEFT JOIN sale_products l ON l.id=ref.value->>'saleLineId' AND l.sale_id=ref.value->>'saleId'
    LEFT JOIN sales s ON s.business_id=p.business_id AND s.id=l.sale_id
    LEFT JOIN sale_product_commission c ON c.business_id=s.business_id AND c.sale_product_id=l.id AND c.employee_id=p.employee_id
      AND (${commissionKey})=ref.value->>'sourceKey'
    LEFT JOIN branches br ON br.business_id=c.business_id AND br.id=c.branch_id
    WHERE t.business_id=? AND t.payslip_id=? AND t.source='commission_total' AND ref.value->>'sourceKey' IS NOT NULL
    ORDER BY t.component_code,ref.key`,
    businessId,
    payslipId,
  ).all<
    Omit<
      PayrollPayslipDetail["commissionDetails"][number],
      "amountMinor" | "isReduction" | "source"
    > & {
      savedAmount: number;
      savedCurrency: PayrollCurrency;
      savedRate: string;
      savedBranch: string;
    }
  >();
  const changed = new Set<string>();
  const commissionDetails: PayrollPayslipDetail["commissionDetails"] = [];
  for (const {
    savedAmount,
    savedCurrency,
    savedRate,
    savedBranch,
    ...row
  } of results) {
    const { originalMinor, originalCurrency, exchangeRate } = row;
    if (
      originalMinor === null ||
      originalCurrency === null ||
      exchangeRate === null
    ) {
      changed.add(row.code);
      continue;
    }
    if (
      originalMinor !== savedAmount ||
      originalCurrency !== savedCurrency ||
      exchangeRate !== savedRate ||
      row.earningBranchId !== savedBranch
    )
      changed.add(row.code);
    commissionDetails.push({
      ...row,
      amountMinor: commissionInPayrollCurrency(
        { originalMinor, originalCurrency, exchangeRate },
        currency,
      ),
      isReduction: 0,
      source: "pos",
    });
  }
  return { commissionDetails, changedCommissionCodes: [...changed] };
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

export const pendingRefundSelect = `SELECT origin.value->>'id' AS id, reversal.id AS reversalId, prior.employee_id AS employeeId,
  origin.value->>'saleLineId' AS saleLineId,origin.value->>'saleId' AS saleId,origin.value->>'earningBranchId' AS earningBranchId,
  br.name AS earningBranchName,origin.value->>'originalMinor' AS originalMinor,
  origin.value->>'originalCurrency' AS originalCurrency,origin.value->>'exchangeRate' AS exchangeRate,
  origin.value->>'amountMinor' AS paidMinor, prior.currency AS paidCurrency,'refund/'||(origin.value->>'sourceKey') AS sourceKey
  FROM payroll_run current
  JOIN payroll_run earned ON earned.business_id=current.business_id AND earned.period_start<current.period_start AND earned.finalized_at IS NOT NULL
  JOIN payroll_payslip prior ON prior.business_id=earned.business_id AND prior.run_id=earned.id
  JOIN employee e ON e.business_id=prior.business_id AND e.id=prior.employee_id AND e.allow_payroll_generation=1
  JOIN payroll_payslip_line total ON total.business_id=prior.business_id AND total.payslip_id=prior.id AND total.source='commission_total'
  JOIN json_each(total.commission_refs_json) origin ON origin.value->>'sourceKey' IS NOT NULL AND origin.value->>'amountMinor'>0
  LEFT JOIN branches br ON br.business_id=prior.business_id AND br.id=origin.value->>'earningBranchId'
  JOIN sales reversal ON reversal.business_id=current.business_id AND reversal.reverses_sale_id=origin.value->>'saleId' AND reversal.status='paid'
    AND reversal.settled_at<current.settlement_end
  WHERE current.business_id=?1 AND current.id=?2 AND current.finalized_at IS NULL AND current.cancelled_at IS NULL
    AND (current.branch_id IS NULL OR origin.value->>'earningBranchId'=current.branch_id)
    AND NOT EXISTS (SELECT 1 FROM payroll_payslip_line reviewed
      WHERE reviewed.business_id=current.business_id AND reviewed.source_key='refund/'||(origin.value->>'sourceKey') AND
        (reviewed.claimed_at IS NOT NULL OR EXISTS (SELECT 1 FROM payroll_payslip draft
          WHERE draft.business_id=current.business_id AND draft.id=reviewed.payslip_id AND draft.run_id=current.id)))`;

export type PayrollRefund = Omit<PayrollCommission, "code"> & {
  id: string;
  reversalId: string;
  paidMinor: number;
  paidCurrency: PayrollCurrency;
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
) =>
  currency === refund.paidCurrency
    ? refund.paidMinor
    : commissionInPayrollCurrency(refund, currency);
