import type { PayrollRun } from "../../../shared/employeePayroll";
import type { AttendanceActor } from "./attendanceAccess";
import {
  conflict,
  integer,
  invalid,
  optionalText,
  recordId,
  sql,
} from "./posApiCore";

type Context = { db: D1Database; actor: AttendanceActor; now: string };

export async function cancelPayrollPayments(
  { db, actor, now }: Context,
  run: PayrollRun,
  payslipIds: string[],
  body: Record<string, unknown>,
) {
  const revision = integer(body.revision, "payroll revision", 0);
  const requestId = recordId(body.requestId, "payment cancellation request");
  const note = optionalText(body.note, "cancellation reason", 1000);
  if (!note) invalid("Enter a reason for cancelling the recorded payment.");
  if (
    !payslipIds.length ||
    payslipIds.length > 1000 ||
    new Set(payslipIds).size !== payslipIds.length
  )
    invalid("Select between 1 and 1,000 different paid payslips.");
  const ids = JSON.stringify([...payslipIds].sort());
  const fingerprint = JSON.stringify({ revision, ids, note });
  async function replayed() {
    const encoded = await sql(
      db,
      `SELECT h.value AS event FROM payroll_run r,json_each(r.history_json) h
      WHERE r.business_id=? AND r.id=? AND json_extract(h.value,'$.action')='cancel-payment'
        AND json_extract(h.value,'$.requestId')=? LIMIT 1`,
      actor.businessId,
      run.id,
      requestId,
    ).first<string>("event");
    if (!encoded) return false;
    const previous = JSON.parse(encoded);
    if (
      previous.requestFingerprint !== fingerprint ||
      previous.actorId !== actor.userId
    )
      conflict(
        "This cancellation request was already used for different payments.",
      );
    return true;
  }
  if (await replayed()) return;
  if (!run.finalizedAt || run.cancelledAt)
    invalid("Only payments on finalized payroll can be cancelled.");
  if (revision !== run.revision)
    conflict("Payroll changed. Refresh before cancelling payments.");
  const selected = `FROM payroll_payslip p JOIN payroll_payment pay
    ON pay.business_id=p.business_id AND pay.payslip_id=p.id AND pay.branch_id=p.branch_id
    WHERE p.business_id=?1 AND p.run_id=?2 AND p.id IN (SELECT value FROM json_each(?3))`;
  try {
    await db.batch([
      // A failed guard rolls back the entire batch. Recheck ownership and every payment at write time.
      sql(
        db,
        `UPDATE payroll_run AS r SET revision=CASE WHEN r.revision=?4
        AND r.finalized_at IS NOT NULL AND r.cancelled_at IS NULL
        AND EXISTS (SELECT 1 FROM memberships m WHERE m.business_id=r.business_id AND m.user_id=?5 AND m.role='owner')
        AND (SELECT count(*) ${selected})=?6 THEN revision+1 ELSE NULL END
        WHERE r.business_id=?1 AND r.id=?2`,
        actor.businessId,
        run.id,
        ids,
        revision,
        actor.userId,
        payslipIds.length,
      ),
      // Archive the full original payment before removing it from the active-payment table.
      sql(
        db,
        `UPDATE payroll_run SET history_json=json_insert(history_json,'$[#]',json_object(
        'action','cancel-payment','requestId',?4,'requestFingerprint',?5,
        'actorId',?6,'actorName',(SELECT display_name FROM users WHERE id=?6),'at',?7,
        'revision',revision,'note',?8,'changes',json('[]'),'payments',json((SELECT json_group_array(json_object(
          'payslipId',p.id,'employeeId',p.employee_id,'employeeName',p.employee_name,'currency',p.currency,
          'amountMinor',pay.amount_minor,'paidOn',pay.paid_on,'method',pay.method,'reference',pay.reference,
          'recordedAt',pay.recorded_at,'recordedBy',pay.recorded_by
        ) ORDER BY p.employee_name,p.id) ${selected})))) WHERE business_id=?1 AND id=?2`,
        actor.businessId,
        run.id,
        ids,
        requestId,
        fingerprint,
        actor.userId,
        now,
        note,
      ),
      sql(
        db,
        `DELETE FROM payroll_payment WHERE business_id=?1 AND payslip_id IN (
        SELECT id FROM payroll_payslip WHERE business_id=?1 AND run_id=?2 AND id IN (SELECT value FROM json_each(?3)))`,
        actor.businessId,
        run.id,
        ids,
      ),
    ]);
  } catch (cause) {
    if (
      !String(cause).includes(
        "NOT NULL constraint failed: payroll_run.revision",
      )
    )
      throw cause;
    if (await replayed()) return;
    conflict(
      "Some selected payments or your access changed. Refresh payroll and try again.",
    );
  }
}
