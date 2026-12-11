import { salaryAdvanceComponentCode } from "../../../shared/employeeSalaryAdvance";
import type { AttendanceActor } from "./attendanceAccess";
import { payslipTotals } from "./payrollSources";
import { sql } from "./posApiCore";

const automaticSource = "advance-auto/";
const autoLines = `SELECT line.id,line.source_key,line.amount_minor
  FROM payroll_payslip p JOIN payroll_payslip_line line ON line.business_id=p.business_id AND line.payslip_id=p.id
  WHERE p.business_id=?1 AND p.run_id=?2 AND line.component_code='${salaryAdvanceComponentCode}'
    AND line.source_key LIKE '${automaticSource}%'`;

export function calculatePayrollAdvanceDeductions(
  { db, actor, now }: { db: D1Database; actor: AttendanceActor; now: string },
  runId: string,
) {
  const scope = [actor.businessId, runId] as const;
  const updateAdvanceRevisions = () =>
    sql(
      db,
      `UPDATE employee_salary_advance SET revision=revision+1,updated_at=?3
    WHERE business_id=?1 AND id IN (SELECT repayment.advance_id FROM (${autoLines}) line
      JOIN employee_salary_advance_repayment repayment ON repayment.business_id=?1 AND repayment.payslip_line_id=line.id)`,
      ...scope,
      now,
    );

  // Delete only generated lines. Their linked draft repayments cascade, releasing the reserved amounts before allocation.
  return [
    updateAdvanceRevisions(),
    sql(
      db,
      `DELETE FROM payroll_payslip_line WHERE business_id=?1 AND id IN (SELECT id FROM (${autoLines}))`,
      ...scope,
    ),
    sql(
      db,
      `WITH totals AS (${payslipTotals}), balances AS (
        SELECT p.id AS payslipId,a.id AS advanceId,a.advanced_on AS advancedOn,a.created_at AS createdAt,a.reason,
          t.gross-t.deductions AS netMinor,
          a.amount_minor-coalesce((SELECT sum(rep.amount_minor) FROM employee_salary_advance_repayment_status rep
            WHERE rep.business_id=a.business_id AND rep.advance_id=a.id AND rep.status<>'cancelled'),0) AS availableMinor
        FROM payroll_payslip p JOIN payroll_run r ON r.business_id=p.business_id AND r.id=p.run_id
        JOIN employee e ON e.business_id=p.business_id AND e.id=p.employee_id AND e.allow_payroll_generation=1
        JOIN totals t ON t.payslipId=p.id
        JOIN employee_salary_advance a ON a.business_id=p.business_id AND a.employee_id=p.employee_id
          AND a.branch_id=p.branch_id AND a.currency=p.currency AND a.advanced_on<r.period_end
        WHERE p.business_id=?1 AND p.run_id=?2 AND t.gross>t.deductions
          AND NOT EXISTS (SELECT 1 FROM employee_salary_advance_repayment_status rep
            WHERE rep.business_id=a.business_id AND rep.advance_id=a.id AND rep.run_id=r.id AND rep.status='scheduled')
      ), allocations AS (
        SELECT *,min(availableMinor,netMinor-coalesce(sum(availableMinor) OVER (
          PARTITION BY payslipId ORDER BY advancedOn,createdAt,advanceId ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING),0)) AS deductionMinor
        FROM balances WHERE availableMinor>0
      ) INSERT INTO payroll_payslip_line
      (id,business_id,payslip_id,component_code,label,direction,amount_minor,reason,source,source_key,created_by,updated_at)
      SELECT 'payline_'||lower(hex(randomblob(16))),c.business_id,a.payslipId,c.code,c.label,c.direction,
        a.deductionMinor,a.reason,'manual','${automaticSource}'||a.advanceId,?3,?4
      FROM allocations a JOIN payroll_component c ON c.business_id=?1 AND c.code='${salaryAdvanceComponentCode}'
      WHERE a.deductionMinor>0`,
      ...scope,
      actor.userId,
      now,
    ),
    sql(
      db,
      `INSERT INTO employee_salary_advance_repayment
      (id,business_id,advance_id,amount_minor,method,payslip_line_id,recorded_by,recorded_at)
      SELECT 'advpayment_'||lower(hex(randomblob(16))),?1,substr(line.source_key,${automaticSource.length + 1}),
        line.amount_minor,'payroll',line.id,?3,?4 FROM (${autoLines}) line`,
      ...scope,
      actor.userId,
      now,
    ),
    updateAdvanceRevisions(),
  ];
}
