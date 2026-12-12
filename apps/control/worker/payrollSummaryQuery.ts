import {
  payrollSummaryMetrics,
  type PayrollSummaryGroup,
  type PayrollSummaryResult,
} from "../../../shared/payrollSummaryReport";
import { recordedPayrollAttendanceStatus } from "./attendanceStatusSql";
import { payrollPreparerSql, payrollRunStatusSql } from "./payrollWorkflow";

const groups = {
  period: { key: "period", label: "period" },
  branch: { key: "branchId", label: "branchName" },
  employee: { key: "employeeId", label: "employeeLabel" },
} as const;

const figures = `count(DISTINCT employeeId) AS employees,count(*) AS payslips,
  sum(gross) AS gross_minor,sum(deductions) AS deductions_minor,
  sum(net) AS net_minor,sum(paid) AS paid_minor,sum(outstanding) AS outstanding_minor`;

const figuresJson = (alias: string) =>
  payrollSummaryMetrics.map((key) => `'${key}',${alias}.${key}`).join(",");

// CROSS JOIN keeps the match on each scoped employee and branch ahead of the date-range lookup.
function attendanceCtes(key: string) {
  return `, marked AS MATERIALIZED (
    SELECT s.${key} AS groupKey,s.currency,${recordedPayrollAttendanceStatus} AS status
    FROM scope s
    CROSS JOIN employee e ON e.business_id=s.business_id AND e.id=s.employeeId
    CROSS JOIN attendance a ON a.business_id=s.business_id AND a.employee_id=s.employeeId AND a.branch_id=s.branchId
      AND a.work_date>=s.period AND a.work_date<s.periodEnd
  ), attendance_by_group AS MATERIALIZED (
    SELECT groupKey,currency,sum(status IS 'present') AS present,sum(status IS 'absent') AS absent
    FROM marked GROUP BY groupKey,currency
  ), attendance_totals AS (
    SELECT currency,sum(present) AS present,sum(absent) AS absent
    FROM attendance_by_group GROUP BY currency
  )`;
}

function componentCtes(key: string, paged: boolean) {
  return `, amounts_by_group AS MATERIALIZED (
    SELECT s.${key} AS groupKey,s.currency,l.code,sum(l.amount) AS amount
    FROM scope s JOIN line_amounts l ON l.payslipId=s.id
    GROUP BY groupKey,s.currency,l.code
  ), components_by_group AS (
    SELECT a.groupKey,a.currency,json_group_object(a.code,a.amount) AS amounts
    FROM amounts_by_group a
    ${paged ? "JOIN page_rows p ON p.groupKey=a.groupKey AND p.currency=a.currency" : ""}
    GROUP BY a.groupKey,a.currency
  ), component_totals AS (
    SELECT currency,json_group_object(code,amount) AS amounts FROM (
      SELECT currency,code,sum(amount) AS amount FROM amounts_by_group GROUP BY currency,code
    ) GROUP BY currency
  )`;
}

export function payrollSummarySql(
  group: PayrollSummaryGroup,
  { by, direction }: PayrollSummaryResult["sort"],
  {
    paged,
    filterBranch,
    includeAttendance,
    includeComponents,
  }: {
    paged: boolean;
    filterBranch: boolean;
    includeAttendance: boolean;
    includeComponents: boolean;
  },
) {
  const { key, label } = groups[group];
  const sort = `${by.endsWith("_minor") ? "currency ASC," : ""}${by} COLLATE NOCASE ${direction},id ASC`;
  const detailJson =
    (includeAttendance
      ? ",'attendance',json_object('present',coalesce(a.present,0),'absent',coalesce(a.absent,0))"
      : "") +
    (includeComponents
      ? ",'componentAmounts',json(coalesce(c.amounts,'{}'))"
      : "");
  // Materialize the scope and source amounts once for the rows, totals, chart and optional columns.
  return `WITH access AS MATERIALIZED (
    SELECT m.role,m.branch_access_restricted AS restricted
    FROM memberships m JOIN users u ON u.id=m.user_id
    WHERE m.business_id=?1 AND m.user_id=?2 AND (m.role='owner' OR (${payrollPreparerSql}))
  ), grants AS MATERIALIZED (
    SELECT branch_id FROM user_branch_grants
    WHERE business_id=?1 AND user_id=?2 AND EXISTS (SELECT 1 FROM access WHERE role='manager' AND restricted=1)
  ), runs AS MATERIALIZED (
    SELECT r.id,r.business_id,r.period_start,r.period_end,r.finalized_at,a.role,a.restricted
    FROM access a CROSS JOIN payroll_run r
    WHERE r.business_id=?1 AND r.cancelled_at IS NULL AND r.period_start<=?4 AND r.period_end>?3
      AND (?6='' OR (${payrollRunStatusSql})=?6)
      AND (a.role='owner' OR (r.branch_id IS NOT NULL AND (a.restricted=0 OR r.branch_id IN grants)))
  ), scope AS MATERIALIZED (
    SELECT p.id,p.business_id,p.employee_id AS employeeId,p.branch_id AS branchId,
      p.branch_name AS branchName,p.employee_name ||
        CASE WHEN p.employee_code<>'' THEN ' ('||p.employee_code||')' ELSE '' END AS employeeLabel,
      p.currency,r.period_start AS period,r.period_end AS periodEnd,r.finalized_at AS finalizedAt,
      p.gross_minor AS savedGross,p.deduction_minor AS savedDeductions,p.net_minor AS savedNet
    FROM runs r CROSS JOIN payroll_payslip p ON p.run_id=r.id AND p.business_id=r.business_id
    WHERE (r.role='owner' OR r.restricted=0 OR p.branch_id IN grants)
      ${filterBranch ? "AND p.branch_id=?5" : ""}
      AND (?7='' OR instr(lower(p.employee_name),lower(?7))>0 OR instr(lower(p.employee_code),lower(?7))>0)
  ), line_amounts AS MATERIALIZED (
    SELECT s.id AS payslipId,l.component_code AS code,l.direction,
      sum(CASE WHEN l.is_reduction=1 THEN -l.amount_minor ELSE l.amount_minor END) AS amount
    FROM scope s CROSS JOIN payroll_payslip_line l ON l.business_id=s.business_id AND l.payslip_id=s.id
    ${includeComponents ? "" : "WHERE s.savedNet IS NULL"}
    GROUP BY s.id,l.component_code,l.direction
  ), draft AS (
    SELECT l.payslipId,
      sum(CASE WHEN l.direction='earning' THEN l.amount ELSE 0 END) AS gross,
      sum(CASE WHEN l.direction='deduction' THEN l.amount ELSE 0 END) AS deductions
    FROM line_amounts l GROUP BY l.payslipId
  ), facts AS MATERIALIZED (
    SELECT s.employeeId,s.branchId,s.branchName,s.employeeLabel,s.period,s.currency,
      coalesce(s.savedGross,d.gross,0) AS gross,coalesce(s.savedDeductions,d.deductions,0) AS deductions,
      coalesce(s.savedNet,coalesce(d.gross,0)-coalesce(d.deductions,0)) AS net,
      coalesce(pay.amount_minor,0) AS paid,
      CASE WHEN s.finalizedAt IS NOT NULL THEN max(0,s.savedNet-coalesce(pay.amount_minor,0)) ELSE 0 END AS outstanding
    FROM scope s LEFT JOIN draft d ON d.payslipId=s.id
    LEFT JOIN payroll_payment pay ON pay.business_id=s.business_id AND pay.payslip_id=s.id
  ), grouped AS MATERIALIZED (
    SELECT ${key} AS groupKey,${key}||':'||currency AS id,max(${label}) AS label,currency,${figures}
    FROM facts GROUP BY ${key},currency
  ), report_count AS MATERIALIZED (
    SELECT count(*) AS total FROM grouped
  ), page_rows AS MATERIALIZED (
    SELECT *,row_number() OVER (ORDER BY ${sort}) AS seq
    FROM grouped ORDER BY ${sort}
    ${paged ? "LIMIT ?8 OFFSET (?8 * min(?9-1,max(0,((SELECT total FROM report_count)-1)/?8)))" : ""}
  ), totals AS (
    SELECT currency,${figures} FROM facts GROUP BY currency
  ), chart AS (
    SELECT period,currency,${figures} FROM facts GROUP BY period,currency
  )
  ${includeAttendance ? attendanceCtes(key) : ""}
  ${includeComponents ? componentCtes(key, paged) : ""}
  , results AS (
  SELECT 'count' AS section,0 AS seq,json_object('total',total) AS payload FROM report_count
  UNION ALL
  SELECT 'row',p.seq,json_object('id',p.id,'label',p.label,'currency',p.currency,${figuresJson("p")}${detailJson})
  FROM page_rows p
  ${includeAttendance ? "LEFT JOIN attendance_by_group a ON a.groupKey=p.groupKey AND a.currency=p.currency" : ""}
  ${includeComponents ? "LEFT JOIN components_by_group c ON c.groupKey=p.groupKey AND c.currency=p.currency" : ""}
  UNION ALL
  SELECT 'total',t.currency,json_object('currency',t.currency,${figuresJson("t")}${detailJson})
  FROM totals t
  ${includeAttendance ? "LEFT JOIN attendance_totals a ON a.currency=t.currency" : ""}
  ${includeComponents ? "LEFT JOIN component_totals c ON c.currency=t.currency" : ""}
  UNION ALL
  SELECT 'chart',d.period||d.currency,json_object('period',d.period,'currency',d.currency,${figuresJson("d")}) FROM chart d
  )
  SELECT section,payload FROM results
  ORDER BY section,CASE WHEN section='total' AND seq='USD' THEN 0 ELSE 1 END,seq`;
}
