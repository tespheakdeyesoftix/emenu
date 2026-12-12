import { bookingDateAt } from "../../../shared/booking";
import { localInstant } from "../../../shared/bookingTime";
import type {
  PayrollCurrency,
  PayrollOverview,
} from "../../../shared/employeePayroll";
import { salaryAdvanceComponentCode } from "../../../shared/employeeSalaryAdvance";
import type { AttendanceActor } from "./attendanceAccess";
import {
  commissionInPayrollCurrency,
  payrollBaseEligible,
  selectEligibleCommissions,
  type PayrollCommission,
} from "./payrollSources";
import { payrollBranchAccess } from "./payrollWorkflow";
import { invalid, recordId, respond, sql } from "./posApiCore";

type Estimate = {
  basicMinor: number;
  standardMinor: number;
  otMinor: number;
  advanceMinor: number;
};
type ForecastEmployee = {
  employeeId: string;
  branchId: string;
  currency: PayrollCurrency;
};
type SavedTotal = Estimate & {
  month: string;
  currency: PayrollCurrency;
  netMinor: number | null;
};

const emptyEstimate = (): Estimate => ({
  basicMinor: 0,
  standardMinor: 0,
  otMinor: 0,
  advanceMinor: 0,
});
const netEstimate = (row: Estimate) =>
  row.basicMinor + row.standardMinor + row.otMinor - row.advanceMinor;

function monthOffset(start: string, offset: number) {
  const date = new Date(`${start}T00:00:00Z`);
  date.setUTCMonth(date.getUTCMonth() + offset);
  return date.toISOString().slice(0, 10);
}

// Branches without a run use live salary and advance inputs. Commission estimates also cover existing runs.
const forecast = `WITH uncovered_branches AS (
  SELECT '' AS id,b.business_id,b.id AS branch_id,?4 AS period_start,?5 AS period_end,
    ?6 AS settlement_start,?7 AS settlement_end
  FROM branches b WHERE b.business_id=?1 AND b.is_active=1 AND (?3 IS NULL OR b.id=?3)
    AND ${payrollBranchAccess("b.business_id", "b.id", "?2")}
    AND NOT EXISTS (SELECT 1 FROM payroll_run r WHERE r.business_id=b.business_id
      AND r.period_start=?4 AND r.cancelled_at IS NULL AND (r.branch_id=b.id OR r.branch_id IS NULL)
      AND ${payrollBranchAccess("r.business_id", "r.branch_id", "?2")})
)`;

export async function employeePayrollOverview(
  db: D1Database,
  actor: AttendanceActor,
  url: URL,
  now: string,
) {
  const selectedBranch = url.searchParams.get("branchId");
  const branchId = selectedBranch
    ? recordId(selectedBranch, "payroll branch")
    : null;
  const periodStart = `${bookingDateAt(Date.parse(now), actor.timezone).slice(0, 7)}-01`;
  const periodEnd = monthOffset(periodStart, 1);
  const settlementStart = localInstant(periodStart, "00:00", actor.timezone);
  const settlementEnd = localInstant(periodEnd, "00:00", actor.timezone);
  if (!settlementStart || !settlementEnd) invalid("Invalid payroll month.");
  const months = Array.from({ length: 6 }, (_, index) =>
    monthOffset(periodStart, index - 5),
  );
  const scope = [actor.businessId, actor.userId, branchId] as const;
  const forecastScope = [
    ...scope,
    periodStart,
    periodEnd,
    settlementStart,
    settlementEnd,
  ] as const;

  const [base, commissions, advances, saved, business] = await db.batch([
    sql(
      db,
      `${forecast}
      SELECT e.id AS employeeId,r.branch_id AS branchId,coalesce(e.basic_salary_currency,b.currency) AS currency,
        e.basic_salary AS basicMinor
      FROM uncovered_branches r JOIN employee e ON e.business_id=r.business_id AND e.primary_branch_id=r.branch_id
      JOIN businesses b ON b.id=r.business_id
      WHERE e.basic_salary IS NOT NULL AND ${payrollBaseEligible}`,
      ...forecastScope,
    ),
    sql(
      db,
      `${forecast}, forecast AS (
        SELECT id,business_id,branch_id,period_start,period_end,settlement_start,settlement_end FROM uncovered_branches
        UNION ALL
        SELECT r.id,r.business_id,r.branch_id,r.period_start,r.period_end,r.settlement_start,r.settlement_end
        FROM payroll_run r WHERE r.business_id=?1 AND r.period_start=?4 AND r.cancelled_at IS NULL
          AND (?3 IS NULL OR r.branch_id=?3 OR r.branch_id IS NULL)
          AND ${payrollBranchAccess("r.business_id", "r.branch_id", "?2")}
      ), eligible AS (${selectEligibleCommissions("forecast")})
      SELECT c.employeeId,coalesce(p.branch_id,c.earningBranchId) AS branchId,c.originalMinor,c.originalCurrency,c.exchangeRate,c.code,
        coalesce(p.currency,e.basic_salary_currency,b.currency) AS currency,count(*) AS quantity
      FROM eligible c JOIN employee e ON e.business_id=?1 AND e.id=c.employeeId JOIN businesses b ON b.id=e.business_id
      LEFT JOIN payroll_payslip p ON p.business_id=e.business_id AND p.run_id=c.runId AND p.employee_id=c.employeeId
      WHERE ?3 IS NULL OR coalesce(p.branch_id,c.earningBranchId)=?3
      GROUP BY c.employeeId,coalesce(p.branch_id,c.earningBranchId),c.originalMinor,c.originalCurrency,c.exchangeRate,c.code,
        coalesce(p.currency,e.basic_salary_currency,b.currency)`,
      ...forecastScope,
    ),
    sql(
      db,
      `${forecast}, balances AS (
      SELECT a.employee_id AS employeeId,a.branch_id AS branchId,a.currency,
        a.amount_minor-coalesce((SELECT sum(rep.amount_minor) FROM employee_salary_advance_repayment_status rep
          WHERE rep.business_id=a.business_id AND rep.advance_id=a.id AND rep.status<>'cancelled'),0) AS balance
      FROM uncovered_branches r JOIN employee_salary_advance a ON a.business_id=r.business_id AND a.branch_id=r.branch_id
      WHERE a.advanced_on<r.period_end
    ) SELECT employeeId,branchId,currency,sum(balance) AS availableMinor
      FROM balances WHERE balance>0 GROUP BY employeeId,branchId,currency`,
      ...forecastScope,
    ),
    sql(
      db,
      `WITH scoped AS (
      SELECT r.period_start AS month,r.finalized_at,p.id,p.currency,p.net_minor
      FROM payroll_run r JOIN payroll_payslip p ON p.business_id=r.business_id AND p.run_id=r.id
      WHERE r.business_id=?1 AND (?3 IS NULL OR p.branch_id=?3)
        AND ${payrollBranchAccess("r.business_id", "r.branch_id", "?2")}
        AND r.cancelled_at IS NULL AND (r.period_start=?4 OR (r.period_start>=?5 AND r.period_start<?4 AND r.finalized_at IS NOT NULL))
    ) SELECT p.month,p.currency,
        coalesce(sum(CASE WHEN l.component_code='BASIC_SALARY' THEN l.amount ELSE 0 END),0) AS basicMinor,
        coalesce(sum(CASE WHEN l.component_code='STANDARD_COMMISSION' THEN l.amount ELSE 0 END),0) AS standardMinor,
        coalesce(sum(CASE WHEN l.component_code='OT_COMMISSION' THEN l.amount ELSE 0 END),0) AS otMinor,
        coalesce(sum(CASE WHEN l.component_code='${salaryAdvanceComponentCode}' THEN l.amount ELSE 0 END),0) AS advanceMinor,
        NULL AS netMinor
      FROM scoped p LEFT JOIN (
        SELECT l.payslip_id,l.component_code,CASE
          WHEN l.source='commission_total' AND current.finalized_at IS NULL THEN l.legacy_commission_minor
          WHEN l.is_reduction=1 THEN -l.amount_minor ELSE l.amount_minor END AS amount
        FROM scoped current JOIN payroll_payslip_line l ON l.business_id=?1 AND l.payslip_id=current.id
        WHERE current.month=?4
      ) l ON l.payslip_id=p.id
      WHERE p.month=?4 GROUP BY p.currency
    UNION ALL SELECT month,currency,0,0,0,0,sum(net_minor)
      FROM scoped WHERE month<?4 GROUP BY month,currency`,
      ...scope,
      periodStart,
      months[0],
    ),
    sql(db, "SELECT currency FROM businesses WHERE id=?", actor.businessId),
  ]);

  const projected = new Map<string, Estimate & { currency: PayrollCurrency }>();
  const employeeKey = (row: ForecastEmployee) =>
    JSON.stringify([row.employeeId, row.branchId, row.currency]);
  function forecastTotal(row: ForecastEmployee) {
    const key = employeeKey(row);
    let total = projected.get(key);
    if (!total) {
      total = { ...emptyEstimate(), currency: row.currency };
      projected.set(key, total);
    }
    return total;
  }
  for (const row of base.results as (ForecastEmployee & {
    basicMinor: number;
  })[])
    forecastTotal(row).basicMinor += row.basicMinor;
  for (const row of commissions.results as (ForecastEmployee &
    PayrollCommission & { quantity: number })[]) {
    const total = forecastTotal(row);
    const field =
      row.code === "STANDARD_COMMISSION" ? "standardMinor" : "otMinor";
    total[field] +=
      commissionInPayrollCurrency(row, row.currency) * row.quantity;
  }
  for (const row of advances.results as (ForecastEmployee & {
    availableMinor: number;
  })[]) {
    const total = projected.get(employeeKey(row));
    if (total)
      total.advanceMinor = Math.min(
        row.availableMinor,
        Math.max(0, netEstimate(total)),
      );
  }

  const estimates = new Map<PayrollCurrency, Estimate>();
  const history = new Map<PayrollCurrency, Map<string, number | null>>();
  for (const {
    month,
    currency,
    netMinor,
    ...total
  } of saved.results as SavedTotal[]) {
    if (month === periodStart) estimates.set(currency, total);
    else {
      const monthly = history.get(currency) ?? new Map<string, number | null>();
      monthly.set(month, netMinor);
      history.set(currency, monthly);
    }
  }
  for (const { currency, ...row } of projected.values()) {
    const estimate = estimates.get(currency) ?? emptyEstimate();
    estimate.basicMinor += row.basicMinor;
    estimate.standardMinor += row.standardMinor;
    estimate.otMinor += row.otMinor;
    estimate.advanceMinor += row.advanceMinor;
    estimates.set(currency, estimate);
  }
  const defaultCurrency =
    (business.results[0] as { currency?: PayrollCurrency } | undefined)
      ?.currency ?? "USD";
  const currencies = new Set([...estimates.keys(), ...history.keys()]);
  if (!currencies.size) currencies.add(defaultCurrency);
  return respond({
    periodStart,
    periodEnd,
    currencies: [...currencies]
      .sort(
        (a, b) => Number(b === defaultCurrency) - Number(a === defaultCurrency),
      )
      .map((currency) => {
        const estimate = estimates.get(currency) ?? emptyEstimate();
        return {
          currency,
          ...estimate,
          trend: months.map((month) => ({
            month,
            netMinor:
              month === periodStart
                ? netEstimate(estimate)
                : (history.get(currency)?.get(month) ?? null),
          })),
        };
      }),
  } satisfies PayrollOverview);
}
