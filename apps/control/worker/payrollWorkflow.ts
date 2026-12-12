import type {
  PayrollHistoryEvent,
  PayrollRun,
  PayrollRunAction,
} from "../../../shared/employeePayroll";
import { attendanceGrant, type AttendanceActor } from "./attendanceAccess";
import { sql } from "./posApiCore";
import { permissionSql } from "./posPermissions";

type Context = { db: D1Database; actor: AttendanceActor; now: string };

export const payrollPreparerSql = `m.role='manager' AND ${permissionSql("allow_prepare_payroll")}`;

export const payrollRunStatusSql = `CASE WHEN r.cancelled_at IS NOT NULL THEN 'cancelled' WHEN r.finalized_at IS NOT NULL THEN 'finalized'
    WHEN r.approved_revision=r.revision THEN 'approved' WHEN r.submitted_revision=r.revision THEN 'pending'
    WHEN r.changes_requested=1 THEN 'changesRequested' ELSE 'draft' END`;

export async function canPreparePayroll(
  db: D1Database,
  actor: AttendanceActor,
) {
  if (actor.role === "owner") return true;
  if (actor.role !== "manager") return false;
  return Boolean(
    await sql(
      db,
      `SELECT 1 FROM memberships m JOIN users u ON u.id=m.user_id
    WHERE m.business_id=? AND m.user_id=? AND ${payrollPreparerSql}`,
      actor.businessId,
      actor.userId,
    ).first(),
  );
}

export function payrollBranchAccess(
  business: string,
  branch: string,
  user: string,
  ownerOnly = false,
) {
  return `EXISTS (SELECT 1 FROM memberships m JOIN users u ON u.id=m.user_id
    WHERE m.business_id=${business} AND m.user_id=${user}
      AND (m.role='owner'${ownerOnly ? "" : ` OR (${payrollPreparerSql} AND ${branch} IS NOT NULL AND ${attendanceGrant(branch)})`}))`;
}

export function unlockedPayroll(alias: string) {
  return `${alias}.submitted_revision IS NOT ${alias}.revision AND ${alias}.approved_revision IS NOT ${alias}.revision`;
}

export function payrollWriteGuard(
  { db, actor }: Context,
  runId: string,
  revision: number | null,
  {
    draft = true,
    ownerOnly = false,
  }: { draft?: boolean; ownerOnly?: boolean } = {},
) {
  return sql(
    db,
    `UPDATE payroll_run AS r SET revision=CASE WHEN revision=?1
    AND r.finalized_at IS NULL AND r.cancelled_at IS NULL
    AND ${payrollBranchAccess("r.business_id", "r.branch_id", "?2", ownerOnly)}
    ${draft ? `AND ${unlockedPayroll("r")}` : ""} THEN revision+1 ELSE NULL END
    WHERE r.business_id=?3 AND r.id=?4`,
    revision,
    actor.userId,
    actor.businessId,
    runId,
  );
}

export function payrollActions(
  run: PayrollRun,
  actor: AttendanceActor,
  submittedBy: string | null,
  everSubmitted: boolean,
): PayrollRunAction[] {
  const owner = actor.role === "owner";
  const actions: PayrollRunAction[] = [];
  switch (run.status) {
    case "draft":
    case "changesRequested":
      actions.push("edit", "submit");
      break;
    case "pending":
      if (owner) actions.push("approve", "request-changes");
      if (owner || submittedBy === actor.userId) actions.push("withdraw");
      break;
    case "approved":
      if (owner) actions.push("finalize", "revoke-approval");
      break;
    case "finalized":
      if (owner)
        actions.push("record-payment", "cancel-payment", "force-delete");
      break;
  }
  if (owner && !run.finalizedAt) {
    if (!run.cancelledAt) actions.push("cancel");
    if (!everSubmitted) actions.push("delete");
  }
  return actions;
}

const values = `SELECT p.employee_id AS employeeId,p.employee_name AS employeeName,p.currency,
    l.component_code AS code,p.branch_id AS branchId,p.branch_name AS branchName,
    sum(CASE WHEN l.is_reduction=1 THEN -l.amount_minor ELSE l.amount_minor END) AS amountMinor
  FROM payroll_payslip p JOIN payroll_payslip_line l
    ON l.business_id=p.business_id AND l.payslip_id=p.id
  WHERE p.business_id=?1 AND p.run_id=?2
  GROUP BY p.id,l.component_code
  UNION ALL
  SELECT p.employee_id,p.employee_name,p.currency,NULL,p.branch_id,p.branch_name,NULL
  FROM payroll_payslip p WHERE p.business_id=?1 AND p.run_id=?2`;

export function payrollSnapshot({ db, actor }: Context, runId: string) {
  return sql(
    db,
    `SELECT json_group_array(json_array(employeeId,employeeName,currency,code,branchId,branchName,amountMinor)) AS snapshot
    FROM (${values})`,
    actor.businessId,
    runId,
  ).first<string>("snapshot");
}

export function payrollHistoryEntry(
  { db, actor, now }: Context,
  runId: string,
  action: PayrollHistoryEvent["action"],
  note: string | null,
  snapshot: string | null,
) {
  const changes =
    snapshot === null
      ? "'[]'"
      : `(WITH old AS (
    SELECT value->>0 AS employeeId,value->>1 AS employeeName,value->>2 AS currency,
      value->>3 AS code,value->>4 AS branchId,value->>5 AS branchName,value->>6 AS amountMinor FROM json_each(?6)
  ), current AS (${values})
  SELECT json_group_array(json_object(
    'employeeId',coalesce(n.employeeId,o.employeeId),'employeeName',coalesce(n.employeeName,o.employeeName),
    'currency',coalesce(n.currency,o.currency),'code',coalesce(n.code,o.code),
    'beforeMinor',o.amountMinor,'afterMinor',n.amountMinor,
    'beforeBranchId',o.branchId,'afterBranchId',n.branchId,'beforeBranchName',o.branchName,'afterBranchName',n.branchName
  ) ORDER BY coalesce(n.employeeName,o.employeeName),coalesce(n.code,o.code))
  FROM old o FULL JOIN current n ON n.employeeId=o.employeeId AND n.currency=o.currency AND n.code IS o.code
  WHERE n.amountMinor IS NOT o.amountMinor OR (coalesce(n.code,o.code) IS NULL AND n.branchId IS NOT o.branchId))`;
  return sql(
    db,
    `UPDATE payroll_run SET history_json=json_insert(history_json,'$[#]',json_object(
    'action',?3,'actorId',?4,'actorName',(SELECT display_name FROM users WHERE id=?4),
    'at',?5,'revision',revision,'note',?${snapshot === null ? 6 : 7},'changes',json(${changes})
  )) WHERE business_id=?1 AND id=?2`,
    actor.businessId,
    runId,
    action,
    actor.userId,
    now,
    ...(snapshot === null ? [note] : [snapshot, note]),
  );
}
