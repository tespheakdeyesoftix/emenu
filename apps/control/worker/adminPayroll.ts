import { bookingDateAt, validBookingDate } from "../../../shared/booking";
import { localInstant } from "../../../shared/bookingTime";
import {
  isPayrollCommission,
  isManualPayrollComponent,
  payrollEndpoint,
  payrollCommissionCodes,
  payrollOverviewEndpoint,
  payrollRunStatuses,
  type PayrollApprovalRecipient,
  type PayrollCommissionCode,
  type PayrollBranch,
  type PayrollHistoryEvent,
  type PayrollLine,
  type PayrollPayment,
  type PayrollPayslip,
  type PayrollPayslipDetail,
  type PayrollPrintData,
  type PayrollRun,
  type PayrollRunList,
  type PayrollRunDetail,
} from "../../../shared/employeePayroll";
import type { AttendanceActor } from "./attendanceAccess";
import {
  outstandingPayslipAdvances,
  repayAdvanceFromPayslip,
} from "./adminSalaryAdvances";
import {
  payrollAttendanceCounts,
  payrollAttendanceMonth,
} from "./attendanceDays";
import { salaryAdvanceComponentCode } from "../../../shared/employeeSalaryAdvance";
import { calculatePayrollAdvanceDeductions } from "./payrollAdvanceDeductions";
import { cancelPayrollPayments } from "./payrollPaymentCancellation";
import { employeePayrollOverview } from "./payrollOverview";
import {
  readPayrollComponents,
  seedPayrollComponents,
} from "./payrollComponents";
import {
  boolean,
  bodyOf,
  choice,
  conflict,
  integer,
  invalid,
  list,
  MAX_AMOUNT,
  missing,
  newId,
  object,
  optionalText,
  pagination,
  PosError,
  recordId,
  respond,
  sql,
  string,
} from "./posApiCore";
import {
  commissionInPayrollCurrency,
  commissionKey,
  eligibleCommissionSelect,
  eligiblePayrollBranches,
  payslipCommissionDetails,
  payrollBaseEligible,
  payrollCommissions,
  payrollEmployees,
  payrollRefunds,
  payslipTotals,
  pendingRefundSelect,
  refundInPayrollCurrency,
  type PayrollCommission,
} from "./payrollSources";
import {
  canPreparePayroll,
  payrollActions,
  payrollBranchAccess,
  payrollHistoryEntry,
  payrollRunStatusSql as runStatus,
  payrollSnapshot,
  payrollWriteGuard,
} from "./payrollWorkflow";

type Context = { db: D1Database; actor: AttendanceActor; now: string };
type DraftLine = Omit<PayrollLine, "label" | "direction"> & {
  payslipId: string;
  sourceKey: string | null;
};
type DraftCommissionClaim = Omit<
  PayrollCommission,
  "sourceKey" | "earningBranchName"
> & {
  id: string;
  payslipId: string;
  amountMinor: number;
};

const runCommissionLines = `SELECT t.id,t.payslip_id,t.component_code,t.legacy_commission_minor
  FROM payroll_payslip p JOIN payroll_payslip_line t ON t.business_id=p.business_id AND t.payslip_id=p.id
  WHERE p.business_id=?1 AND p.run_id=?2 AND t.source='commission_total'`;

const runColumns = `r.id,r.period_start AS periodStart,r.period_end AS periodEnd,r.timezone,
  r.branch_id AS branchId,(SELECT name FROM branches b WHERE b.business_id=r.business_id AND b.id=r.branch_id) AS branchName,
  r.revision,r.finalized_at AS finalizedAt,r.cancelled_at AS cancelledAt,
  CASE WHEN r.submitted_revision=r.revision OR r.finalized_at IS NOT NULL THEN r.submitted_at END AS submittedAt,
  CASE WHEN r.approved_revision=r.revision OR r.finalized_at IS NOT NULL THEN r.approved_at END AS approvedAt,
  (${runStatus}) AS status`;
const lineColumns = `id,component_code AS code,label,direction,amount_minor AS amountMinor,reason,source,
  is_reduction AS isReduction,
  sale_line_id AS saleLineId,sale_id AS saleId,earning_branch_id AS earningBranchId,
  earning_branch_name AS earningBranchName,original_minor AS originalMinor,
  original_currency AS originalCurrency,exchange_rate AS exchangeRate`;
const paymentColumns = `amount_minor AS amountMinor,paid_on AS paidOn,method,reference,recorded_at AS recordedAt`;

function componentLine(
  payslipId: string,
  code: string,
  amountMinor: number,
  source: PayrollLine["source"],
  reason: string | null = null,
): DraftLine {
  return {
    id: newId("payline"),
    payslipId,
    code,
    amountMinor,
    isReduction: 0,
    reason,
    source,
    sourceKey: code === "BASIC_SALARY" ? "base" : null,
    saleLineId: null,
    saleId: null,
    earningBranchId: null,
    earningBranchName: null,
    originalMinor: null,
    originalCurrency: null,
    exchangeRate: null,
  };
}

function insertLines({ db, actor, now }: Context, lines: DraftLine[]) {
  const statements: D1PreparedStatement[] = [];
  for (let offset = 0; offset < lines.length; offset += 100) {
    statements.push(
      sql(
        db,
        `INSERT INTO payroll_payslip_line
      (id,business_id,payslip_id,component_code,label,direction,amount_minor,is_reduction,reason,source,source_key,
       sale_line_id,sale_id,earning_branch_id,earning_branch_name,original_minor,original_currency,exchange_rate,created_by,updated_at)
      SELECT j.value->>'id',?,j.value->>'payslipId',p.code,p.label,p.direction,j.value->>'amountMinor',j.value->>'isReduction',
        j.value->>'reason',j.value->>'source',j.value->>'sourceKey',j.value->>'saleLineId',j.value->>'saleId',
        j.value->>'earningBranchId',j.value->>'earningBranchName',j.value->>'originalMinor',
        j.value->>'originalCurrency',j.value->>'exchangeRate',?,?
      FROM json_each(?) j JOIN payroll_component p ON p.business_id=? AND p.code=j.value->>'code' WHERE 1
      ON CONFLICT(business_id,payslip_id,source_key) DO NOTHING`,
        actor.businessId,
        actor.userId,
        now,
        JSON.stringify(lines.slice(offset, offset + 100)),
        actor.businessId,
      ),
    );
  }
  return statements;
}

async function readRun({ db, actor }: Context, id: string) {
  const row = await sql(
    db,
    `SELECT ${runColumns},r.submitted_by AS submittedBy,(r.submitted_at IS NOT NULL OR r.approved_at IS NOT NULL) AS everSubmitted,
      CASE
        WHEN r.cancelled_at IS NOT NULL OR r.finalized_at IS NOT NULL THEN NULL
        WHEN r.changes_requested=1 THEN (SELECT value->>'note' FROM json_each(r.history_json)
          WHERE value->>'action' IN ('request-changes','revoke-approval') ORDER BY key DESC LIMIT 1)
        WHEN r.submitted_revision=r.revision AND r.approved_revision IS NOT r.revision THEN
          (SELECT value->>'note' FROM json_each(r.history_json)
            WHERE value->>'action'='submit' ORDER BY key DESC LIMIT 1)
      END AS reviewNote
    FROM payroll_run r WHERE r.business_id=?1 AND r.id=?2 AND ${payrollBranchAccess("r.business_id", "r.branch_id", "?3")}`,
    actor.businessId,
    id,
    actor.userId,
  ).first<PayrollRun & { submittedBy: string | null; everSubmitted: number }>();
  if (!row) missing("Payroll run");
  const { submittedBy, everSubmitted, ...run } = row;
  return {
    ...run,
    allowedActions: payrollActions(
      run,
      actor,
      submittedBy,
      Boolean(everSubmitted),
    ),
  };
}

function payrollBranches(
  { db, actor }: Pick<Context, "db" | "actor">,
  includeHistorical = false,
) {
  return sql(
    db,
    `SELECT b.id,b.name,b.is_active AS isActive FROM branches b WHERE b.business_id=?1 AND (b.is_active=1${
      includeHistorical
        ? " OR EXISTS (SELECT 1 FROM payroll_run r WHERE r.business_id=b.business_id AND r.branch_id=b.id)"
        : ""
    })
    AND ${payrollBranchAccess("b.business_id", "b.id", "?2")} ORDER BY name COLLATE NOCASE,id`,
    actor.businessId,
    actor.userId,
  ).all<PayrollBranch>();
}

async function listRuns({ db, actor }: Context, url: URL) {
  const { limit, offset } = pagination(url);
  const month = url.searchParams.get("month");
  if (month && !/^\d{4}-(0[1-9]|1[0-2])$/.test(month))
    invalid("Choose a valid payroll month.");
  const branch = url.searchParams.get("branchId");
  const status = url.searchParams.get("status");
  const access = `FROM payroll_run r WHERE r.business_id=?1 AND ${payrollBranchAccess("r.business_id", "r.branch_id", "?2")}`;
  const filtered = `${access} AND (?3 IS NULL OR r.period_start=?3)
    AND (?4 IS NULL OR r.branch_id=?4) AND (?5 IS NULL OR (${runStatus})=?5)`;
  const scope = [actor.businessId, actor.userId] as const;
  const filters = [
    ...scope,
    month ? `${month}-01` : null,
    branch ? recordId(branch, "payroll branch") : null,
    status ? choice(status, "payroll status", payrollRunStatuses) : null,
  ] as const;
  const [runs, total, branches, months] = await Promise.all([
    sql(
      db,
      `SELECT ${runColumns},
      (SELECT count(*) FROM payroll_payslip p WHERE p.run_id=r.id) AS employees,
      (SELECT count(*) FROM payroll_payslip p LEFT JOIN payroll_payment pay ON pay.business_id=p.business_id AND pay.payslip_id=p.id
        WHERE p.run_id=r.id AND p.net_minor>0 AND pay.payslip_id IS NULL) AS pendingPayments
      ${filtered} ORDER BY r.period_start DESC,branchName COLLATE NOCASE,(r.cancelled_at IS NOT NULL),r.id LIMIT ?6 OFFSET ?7`,
      ...filters,
      limit,
      offset,
    ).all<PayrollRunList["runs"][number]>(),
    sql(db, `SELECT count(*) AS count ${filtered}`, ...filters).first<number>(
      "count",
    ),
    payrollBranches({ db, actor }, true),
    sql(
      db,
      `SELECT DISTINCT substr(r.period_start, 1, 7) AS month ${access} ORDER BY month DESC`,
      ...scope,
    ).all<{ month: string }>(),
  ]);
  return respond({
    runs: runs.results,
    total: total ?? 0,
    branches: branches.results.filter(({ isActive }) => isActive),
    filterBranches: branches.results,
    months: months.results.map(({ month }) => month),
  } satisfies PayrollRunList);
}

async function readPayslips(
  { db, actor }: Context,
  run: PayrollRun,
  id: string | null = null,
) {
  const { results } = await sql(
    db,
    `WITH totals AS (${payslipTotals})
    SELECT p.id,p.employee_id AS employeeId,p.employee_name AS employeeName,p.employee_code AS employeeCode,
      p.branch_id AS branchId,p.branch_name AS branchName,p.currency,p.needs_base AS needsBase,
      (e.photo_id IS NOT NULL) AS hasPhoto,
      coalesce(p.gross_minor,t.gross) AS grossMinor,coalesce(p.deduction_minor,t.deductions) AS deductionMinor,
      coalesce(p.net_minor,t.gross-t.deductions) AS netMinor,pay.paid_on AS paidOn,
      (p.needs_base=1 AND t.hasBase=0) AS missingBase,0 AS refundReviews,t.componentAmountsJson
    FROM payroll_payslip p JOIN totals t ON t.payslipId=p.id
    LEFT JOIN employee e ON e.business_id=p.business_id AND e.id=p.employee_id
    LEFT JOIN payroll_payment pay ON pay.business_id=p.business_id AND pay.payslip_id=p.id
    WHERE p.business_id=?1 AND p.run_id=?2 AND (?3 IS NULL OR p.id=?3)
    ORDER BY p.employee_name COLLATE NOCASE,p.id`,
    actor.businessId,
    run.id,
    id,
  ).all<
    Omit<PayrollPayslip, "componentAmounts" | "hasPhoto"> & {
      hasPhoto: number;
      componentAmountsJson: string;
    }
  >();
  return results.map(({ componentAmountsJson, hasPhoto, ...row }) => ({
    ...row,
    hasPhoto: Boolean(hasPhoto),
    componentAmounts: JSON.parse(componentAmountsJson) as Record<
      string,
      number
    >,
  }));
}

async function runDetail(context: Context, run: PayrollRun) {
  const [payslips, refunds, components] = await Promise.all([
    readPayslips(context, run),
    payrollRefunds(context.db, context.actor.businessId, run.id),
    readPayrollComponents(context.db, context.actor.businessId),
  ]);
  const counts = new Map<string, number>();
  for (const { employeeId } of refunds.results)
    counts.set(employeeId, (counts.get(employeeId) ?? 0) + 1);
  return respond({
    run,
    components,
    payslips: payslips.map((payslip) => ({
      ...payslip,
      refundReviews: counts.get(payslip.employeeId) ?? 0,
    })),
  } satisfies PayrollRunDetail);
}

async function payslipDetail(
  context: Context,
  run: PayrollRun,
  payslip: PayrollPayslip,
) {
  const { db, actor } = context;
  const [lines, commissionCodes, payment, refunds, staff, outstandingAdvances] =
    await Promise.all([
      sql(
        db,
        `SELECT ${lineColumns} FROM payroll_payslip_line WHERE business_id=? AND payslip_id=?
      ORDER BY (SELECT c.sort_position FROM payroll_component c WHERE c.business_id=payroll_payslip_line.business_id
        AND c.code=payroll_payslip_line.component_code),component_code,updated_at,id`,
        actor.businessId,
        payslip.id,
      ).all<PayrollLine>(),
      sql(
        db,
        `SELECT t.component_code AS code FROM payroll_payslip_line t
        WHERE t.business_id=?1 AND t.payslip_id=?2 AND t.source='commission_total'
        AND EXISTS (SELECT 1 FROM payroll_commission_claim c WHERE c.business_id=t.business_id AND c.payslip_line_id=t.id)`,
        actor.businessId,
        payslip.id,
      ).all<{ code: PayrollCommissionCode }>(),
      sql(
        db,
        `SELECT ${paymentColumns} FROM payroll_payment WHERE business_id=? AND payslip_id=?`,
        actor.businessId,
        payslip.id,
      ).first<PayrollPayment>(),
      payrollRefunds(db, actor.businessId, run.id, payslip.employeeId),
      run.finalizedAt || run.cancelledAt || run.branchId
        ? null
        : payrollEmployees(db, actor.businessId, run, payslip.employeeId),
      !run.allowedActions?.includes("edit")
        ? []
        : outstandingPayslipAdvances(context, run, payslip),
    ]);
  return respond({
    run,
    payslip,
    lines: lines.results,
    commissionCodes: commissionCodes.results.map(({ code }) => code),
    outstandingAdvances,
    payment,
    branches: staff?.results[0]
      ? eligiblePayrollBranches(staff.results[0])
      : [],
    refunds: refunds.results.map((refund) => ({
      id: refund.id,
      reversalId: refund.reversalId,
      saleId: refund.saleId,
      amountMinor: refundInPayrollCurrency(refund, payslip.currency),
      originalMinor: refund.originalMinor,
      originalCurrency: refund.originalCurrency,
      earningBranchName: refund.earningBranchName,
    })),
  } satisfies PayrollPayslipDetail);
}

async function writeDraft(
  context: Context,
  run: PayrollRun,
  revision: number,
  statements: D1PreparedStatement[],
  action: PayrollHistoryEvent["action"] = "edit",
  note: string | null = null,
  options: {
    draft?: boolean;
    ownerOnly?: boolean;
    trackChanges?: boolean;
  } = {},
) {
  const { db } = context;
  if (run.finalizedAt) conflict("This payroll run is finalized.");
  if (run.cancelledAt) conflict("This payroll run is cancelled.");
  if (revision !== run.revision)
    conflict("Payroll changed. Reload before trying again.");
  if (options.draft !== false && !run.allowedActions?.includes("edit"))
    conflict("Return this payroll to review before editing it.");
  const snapshot =
    options.trackChanges === false
      ? null
      : ((await payrollSnapshot(context, run.id)) ?? "[]");
  try {
    await db.batch([
      payrollWriteGuard(context, run.id, revision, options),
      ...statements,
      payrollHistoryEntry(context, run.id, action, note, snapshot),
    ]);
  } catch (error) {
    const message = String(error);
    if (message.includes("ADVANCE_REPAYMENT_LIMIT"))
      conflict(
        "The advance balance changed. Recalculate salary deductions again.",
      );
    if (message.includes("payroll_run.revision")) {
      if (run.status === "approved")
        conflict(
          "Payroll or POS commissions changed. Reload the run and revoke approval before recalculating.",
        );
      if (run.status === "pending")
        conflict(
          "Payroll or POS commissions changed. Reload the run and return it for review before recalculating.",
        );
      conflict(
        "Payroll or POS commissions changed. Reload or refresh commissions before trying again.",
      );
    }
    if (
      message.includes(
        "payroll_commission_claim.business_id, payroll_commission_claim.sale_product_id",
      ) ||
      message.includes(
        "payroll_payslip_line.business_id, payroll_payslip_line.source_key",
      )
    )
      conflict(
        "A commission or refund was already finalized. Refresh the payroll draft.",
      );
    throw error;
  }
}

async function refreshRun(context: Context, run: PayrollRun, revision: number) {
  const { db, actor } = context;
  if (run.finalizedAt) conflict("This payroll run is finalized.");
  const [staff, commissions, refunds, previous, previousCommissions] =
    await Promise.all([
      payrollEmployees(db, actor.businessId, run),
      payrollCommissions(db, actor.businessId, run.id),
      payrollRefunds(db, actor.businessId, run.id),
      readPayslips(context, run),
      sql(
        db,
        `SELECT l.payslip_id AS payslipId,l.component_code AS code,l.legacy_commission_minor AS legacyMinor,
        c.id,CASE WHEN c.id IS NOT NULL THEN ${commissionKey("c")} END AS sourceKey
      FROM (${runCommissionLines}) l LEFT JOIN payroll_commission_claim c ON c.business_id=?1 AND c.payslip_line_id=l.id`,
        actor.businessId,
        run.id,
      ).all<{
        payslipId: string;
        code: string;
        legacyMinor: number;
        id: string | null;
        sourceKey: string | null;
      }>(),
    ]);
  const includedEmployees = new Set(staff.results.map(({ id }) => id));
  const removed = previous.filter(
    ({ employeeId }) => !includedEmployees.has(employeeId),
  );
  const claimIds = new Map<string, string>();
  const commissionAmounts = new Map<string, number>();
  for (const {
    payslipId,
    code,
    legacyMinor,
    id,
    sourceKey,
  } of previousCommissions.results) {
    if (id && sourceKey) claimIds.set(sourceKey, id);
    commissionAmounts.set(`${payslipId}/${code}`, legacyMinor);
  }
  const needed = new Set(
    [...commissions.results, ...refunds.results].map(
      ({ employeeId }) => employeeId,
    ),
  );
  const payslips = new Map<
    string,
    Pick<
      PayrollPayslip,
      "id" | "branchId" | "currency" | "missingBase" | "needsBase"
    >
  >(
    previous
      .filter(({ employeeId }) => includedEmployees.has(employeeId))
      .map((payslip) => [payslip.employeeId, payslip]),
  );
  const newPayslips: (Pick<
    PayrollPayslip,
    | "id"
    | "employeeId"
    | "employeeName"
    | "employeeCode"
    | "branchId"
    | "branchName"
    | "currency"
  > & { needsBase: number })[] = [];
  const reassignments: { id: string; branchId: string; branchName: string }[] =
    [];
  const salaryChanges: { id: string; needsBase: number }[] = [];
  const runBranch =
    run.branchId && run.branchName !== null
      ? { id: run.branchId, name: run.branchName }
      : null;
  const statements: D1PreparedStatement[] = [];
  if (removed.length) {
    statements.push(
      sql(
        db,
        `DELETE FROM payroll_payslip AS p
      WHERE p.business_id=? AND p.run_id=? AND p.id IN (SELECT value FROM json_each(?))
        AND EXISTS (SELECT 1 FROM employee e WHERE e.business_id=p.business_id
          AND e.id=p.employee_id AND e.allow_payroll_generation=0)`,
        actor.businessId,
        run.id,
        JSON.stringify(removed.map(({ id }) => id)),
      ),
    );
  }
  const lines: DraftLine[] = [];
  for (const employee of staff.results) {
    const current = payslips.get(employee.id);
    const branches = runBranch ? [] : eligiblePayrollBranches(employee);
    if (current) {
      if (branches.length === 1 && branches[0].id !== current.branchId) {
        reassignments.push({
          id: current.id,
          branchId: branches[0].id,
          branchName: branches[0].name,
        });
      }
      if (runBranch && current.needsBase !== employee.needsBase)
        salaryChanges.push({ id: current.id, needsBase: employee.needsBase });
      if (
        (runBranch
          ? employee.needsBase && (current.missingBase || !current.needsBase)
          : current.missingBase) &&
        employee.amountMinor !== null &&
        current.currency === employee.currency
      )
        lines.push(
          componentLine(
            current.id,
            "BASIC_SALARY",
            employee.amountMinor,
            "salary",
          ),
        );
      continue;
    }
    if (!employee.needsBase && !needed.has(employee.id)) continue;
    const branch =
      runBranch ??
      branches.find((item) => item.id === employee.primaryBranchId) ??
      branches[0];
    if (!branch)
      conflict(`Assign an eligible payroll branch to ${employee.name}.`);
    const payslip = {
      id: newId("payslip"),
      employeeId: employee.id,
      employeeName: employee.name,
      employeeCode: employee.code,
      branchId: branch.id,
      branchName: branch.name,
      currency: employee.currency,
      needsBase: employee.needsBase,
    };
    newPayslips.push(payslip);
    payslips.set(employee.id, {
      ...payslip,
      missingBase: 0,
    });
    if (employee.needsBase && employee.amountMinor !== null)
      lines.push(
        componentLine(
          payslip.id,
          "BASIC_SALARY",
          employee.amountMinor,
          "salary",
        ),
      );
  }
  for (let offset = 0; offset < salaryChanges.length; offset += 100) {
    const changes = JSON.stringify(salaryChanges.slice(offset, offset + 100));
    statements.push(
      sql(
        db,
        `UPDATE payroll_payslip AS p SET needs_base=j.value->>'needsBase' FROM json_each(?) j
        WHERE p.business_id=? AND p.run_id=? AND p.id=j.value->>'id'`,
        changes,
        actor.businessId,
        run.id,
      ),
      sql(
        db,
        `DELETE FROM payroll_payslip_line WHERE business_id=? AND source_key='base' AND payslip_id IN (
          SELECT value->>'id' FROM json_each(?) WHERE value->>'needsBase'=0
        )`,
        actor.businessId,
        changes,
      ),
    );
  }
  for (let offset = 0; offset < newPayslips.length; offset += 100) {
    statements.push(
      sql(
        db,
        `INSERT INTO payroll_payslip
      (id,business_id,run_id,employee_id,employee_name,employee_code,branch_id,branch_name,currency,needs_base)
      SELECT value->>'id',?,?,value->>'employeeId',value->>'employeeName',value->>'employeeCode',
        value->>'branchId',value->>'branchName',value->>'currency',value->>'needsBase' FROM json_each(?)`,
        actor.businessId,
        run.id,
        JSON.stringify(newPayslips.slice(offset, offset + 100)),
      ),
    );
  }
  for (let offset = 0; offset < reassignments.length; offset += 100) {
    statements.push(
      sql(
        db,
        `UPDATE payroll_payslip AS p SET branch_id=j.value->>'branchId',branch_name=j.value->>'branchName'
      FROM json_each(?) j WHERE p.business_id=? AND p.run_id=? AND p.id=j.value->>'id'`,
        JSON.stringify(reassignments.slice(offset, offset + 100)),
        actor.businessId,
        run.id,
      ),
    );
  }
  const claims: DraftCommissionClaim[] = [];
  for (const {
    sourceKey,
    earningBranchName: _,
    ...commission
  } of commissions.results) {
    const payslip = payslips.get(commission.employeeId);
    if (!payslip)
      conflict("A commission employee changed. Refresh the payroll draft.");
    const key = `${payslip.id}/${commission.code}`;
    const amountMinor = commissionInPayrollCurrency(
      commission,
      payslip.currency,
    );
    claims.push({
      ...commission,
      id: claimIds.get(sourceKey) ?? newId("payref"),
      payslipId: payslip.id,
      amountMinor,
    });
    commissionAmounts.set(key, (commissionAmounts.get(key) ?? 0) + amountMinor);
  }
  const totals = [...payslips.values()].flatMap(({ id: payslipId }) =>
    ["STANDARD_COMMISSION", "OT_COMMISSION"].map((code) => ({
      payslipId,
      code,
      amount: commissionAmounts.get(`${payslipId}/${code}`) ?? 0,
    })),
  );
  for (let offset = 0; offset < totals.length; offset += 50) {
    statements.push(
      sql(
        db,
        `INSERT INTO payroll_payslip_line
      (id,business_id,payslip_id,component_code,label,direction,amount_minor,source,source_key,updated_at,created_by,is_reduction)
      SELECT 'payline_'||lower(hex(randomblob(16))),?1,t.value->>'payslipId',c.code,c.label,c.direction,abs(t.value->>'amount'),
        'commission_total','commission-total/'||c.code,?2,?3,(t.value->>'amount')<0
      FROM json_each(?4) t JOIN payroll_component c ON c.business_id=?1 AND c.code=t.value->>'code' WHERE 1
      ON CONFLICT(business_id,payslip_id,source_key) DO UPDATE SET
        amount_minor=excluded.amount_minor,is_reduction=excluded.is_reduction,label=excluded.label,
        updated_at=excluded.updated_at`,
        actor.businessId,
        context.now,
        actor.userId,
        JSON.stringify(totals.slice(offset, offset + 50)),
      ),
    );
  }
  statements.push(
    sql(
      db,
      `DELETE FROM payroll_commission_claim WHERE business_id=?1 AND issued_at IS NULL
      AND payslip_line_id IN (SELECT id FROM (${runCommissionLines}))`,
      actor.businessId,
      run.id,
    ),
  );
  for (let offset = 0; offset < claims.length; offset += 100) {
    statements.push(
      sql(
        db,
        `INSERT INTO payroll_commission_claim
      (id,business_id,payslip_line_id,sale_product_id,employee_id,rate_type,sale_id,earning_branch_id,
        original_minor,original_currency,exchange_rate,amount_minor)
      SELECT j.value->>'id',?1,l.id,j.value->>'saleLineId',j.value->>'employeeId',j.value->>'rateType',
        j.value->>'saleId',j.value->>'earningBranchId',j.value->>'originalMinor',j.value->>'originalCurrency',
        j.value->>'exchangeRate',j.value->>'amountMinor'
      FROM json_each(?3) j JOIN (${runCommissionLines}) l
        ON l.payslip_id=j.value->>'payslipId' AND l.component_code=j.value->>'code'`,
        actor.businessId,
        run.id,
        JSON.stringify(claims.slice(offset, offset + 100)),
      ),
    );
  }
  statements.push(...insertLines(context, lines));
  if (runBranch) {
    statements.push(
      sql(
        db,
        `DELETE FROM payroll_payslip AS p
      WHERE p.business_id=?1 AND p.run_id=?2 AND p.needs_base=0
        AND NOT EXISTS (SELECT 1 FROM payroll_payslip_line l WHERE l.business_id=p.business_id AND l.payslip_id=p.id
          AND (l.source<>'commission_total' OR l.legacy_commission_minor<>0 OR EXISTS (
            SELECT 1 FROM payroll_commission_claim c WHERE c.business_id=l.business_id AND c.payslip_line_id=l.id)))
        AND p.employee_id NOT IN (SELECT employeeId FROM (${pendingRefundSelect}))`,
        actor.businessId,
        run.id,
      ),
    );
  }
  // Abort the refresh if a roster member was excluded after the source reads.
  statements.push(
    sql(
      db,
      `UPDATE payroll_run SET revision=CASE WHEN ${excludedPayrollPayslip}
    THEN NULL ELSE revision END WHERE business_id=?1 AND id=?2`,
      actor.businessId,
      run.id,
    ),
  );
  if (revision === 0)
    statements.push(...calculatePayrollAdvanceDeductions(context, run.id));
  await writeDraft(
    context,
    run,
    revision,
    statements,
    run.revision === 0 ? "generate" : "refresh",
  );
  return runDetail(context, await readRun(context, run.id));
}

const savedBasicSalaries = `SELECT p.business_id,p.id AS payslipId,e.basic_salary AS amountMinor
  FROM payroll_payslip p
  JOIN employee e ON e.business_id=p.business_id AND e.id=p.employee_id
  JOIN payroll_run r ON r.business_id=p.business_id AND r.id=p.run_id
  JOIN businesses b ON b.id=p.business_id
  WHERE p.business_id=?1 AND p.run_id=?2 AND (?3 IS NULL OR p.id=?3)
    AND p.needs_base=1 AND e.basic_salary IS NOT NULL AND e.allow_payroll_generation=1
    AND (r.branch_id IS NULL OR (${payrollBaseEligible}))
    AND coalesce(e.basic_salary_currency,b.currency)=p.currency`;

async function recalculateBasicSalary(
  context: Context,
  run: PayrollRun,
  revision: number,
  payslipId: string | null = null,
) {
  const { db, actor, now } = context;
  const scope = [actor.businessId, run.id, payslipId] as const;
  if (payslipId) {
    if (!run.allowedActions?.includes("edit"))
      conflict("Return this payroll to review before editing it.");
    const salary = await sql(
      db,
      `SELECT e.basic_salary IS NULL AS missingSalary, EXISTS (${savedBasicSalaries}) AS eligible
      FROM payroll_payslip p JOIN employee e ON e.business_id=p.business_id AND e.id=p.employee_id
      WHERE p.business_id=?1 AND p.run_id=?2 AND p.id=?3`,
      ...scope,
    ).first<{ missingSalary: number; eligible: number }>();
    if (salary?.missingSalary)
      return updatedPayslipDetail(context, run.id, payslipId);
    if (!salary?.eligible)
      invalid(
        "This payslip has no eligible basic salary. Check the branch, salary and currency on the employee profile.",
      );
  }
  await writeDraft(
    context,
    run,
    revision,
    [
      ...(payslipId
        ? [
            sql(
              db,
              `UPDATE payroll_run SET revision=CASE WHEN EXISTS (${savedBasicSalaries})
          THEN revision ELSE NULL END WHERE business_id=?1 AND id=?2`,
              ...scope,
            ),
          ]
        : []),
      sql(
        db,
        `INSERT INTO payroll_payslip_line
      (id,business_id,payslip_id,component_code,label,direction,amount_minor,source,source_key,created_by,updated_at)
      SELECT 'payline_' || lower(hex(randomblob(16))),s.business_id,s.payslipId,c.code,c.label,c.direction,
        s.amountMinor,'salary','base',?4,?5
      FROM (${savedBasicSalaries}) s
      JOIN payroll_component c ON c.business_id=s.business_id AND c.code='BASIC_SALARY'
      WHERE 1
      ON CONFLICT(business_id,payslip_id,source_key) DO UPDATE SET
        amount_minor=excluded.amount_minor,updated_at=excluded.updated_at
      WHERE payroll_payslip_line.amount_minor<>excluded.amount_minor`,
        ...scope,
        actor.userId,
        now,
      ),
    ],
    "recalculate-basic-salary",
  );
  if (payslipId) return updatedPayslipDetail(context, run.id, payslipId);
  return runDetail(context, await readRun(context, run.id));
}

async function createRun(context: Context, body: Record<string, unknown>) {
  const { db, actor, now } = context;
  const month = typeof body.month === "string" ? body.month : "";
  const start = `${month}-01`;
  if (!validBookingDate(start) || !/^20\d\d-(?:0[1-9]|1[0-2])$/.test(month))
    invalid("Choose a valid payroll month.");
  const endDate = new Date(`${start}T00:00:00Z`);
  endDate.setUTCMonth(endDate.getUTCMonth() + 1);
  const end = endDate.toISOString().slice(0, 10);
  const from = localInstant(start, "00:00", actor.timezone);
  const until = localInstant(end, "00:00", actor.timezone);
  if (!from || !until)
    invalid("Payroll month could not be opened in the business timezone.");
  const { results: branches } = await payrollBranches(context);
  const branchId =
    body.branchId === undefined && branches.length === 1
      ? branches[0].id
      : recordId(body.branchId, "payroll branch");
  if (!branches.some(({ id }) => id === branchId))
    invalid("Choose an active payroll branch.");
  await db.batch([
    seedPayrollComponents(db, actor.businessId),
    sql(
      db,
      `INSERT INTO payroll_run
      (id,business_id,period_start,period_end,timezone,settlement_start,settlement_end,created_at,created_by,branch_id)
      SELECT ?1,?2,?3,?4,?5,?6,?7,?8,?9,?10
      WHERE ${payrollBranchAccess("?2", "?10", "?9")}
        AND EXISTS (SELECT 1 FROM branches WHERE business_id=?2 AND id=?10 AND is_active=1)
        AND NOT EXISTS (SELECT 1 FROM payroll_run WHERE business_id=?2 AND period_start=?3 AND branch_id IS NULL AND cancelled_at IS NULL)
      ON CONFLICT(business_id,period_start,branch_id) WHERE cancelled_at IS NULL DO NOTHING`,
      crypto.randomUUID(),
      actor.businessId,
      start,
      end,
      actor.timezone,
      from,
      until,
      now,
      actor.userId,
      branchId,
    ),
  ]);
  const existing = await sql(
    db,
    "SELECT id,branch_id AS branchId FROM payroll_run WHERE business_id=? AND period_start=? AND cancelled_at IS NULL AND (branch_id=? OR branch_id IS NULL)",
    actor.businessId,
    start,
    branchId,
  ).first<{ id: string; branchId: string | null }>();
  if (!existing) missing("Payroll run");
  if (!existing.branchId)
    conflict(
      "A whole-business payroll run already covers this month. Open that run from Payroll runs.",
    );
  const run = await readRun(context, existing.id);
  return run.revision ? runDetail(context, run) : refreshRun(context, run, 0);
}

async function cancelRun(
  context: Context,
  run: PayrollRun,
  revision: number,
  note: string,
) {
  const { db, actor, now } = context;
  await writeDraft(
    context,
    run,
    revision,
    [
      sql(
        db,
        "UPDATE payroll_run SET cancelled_at=?,cancelled_by=? WHERE business_id=? AND id=?",
        now,
        actor.userId,
        actor.businessId,
        run.id,
      ),
    ],
    "cancel",
    note,
    { draft: false, ownerOnly: true, trackChanges: false },
  );
  return runDetail(context, await readRun(context, run.id));
}

async function deleteRun(
  { db, actor }: Context,
  run: PayrollRun,
  revision: number,
) {
  const deleted = await sql(
    db,
    `DELETE FROM payroll_run WHERE business_id=? AND id=? AND revision=? AND finalized_at IS NULL
      AND submitted_at IS NULL AND approved_at IS NULL
      AND EXISTS (SELECT 1 FROM memberships m WHERE m.business_id=payroll_run.business_id AND m.user_id=? AND m.role='owner')`,
    actor.businessId,
    run.id,
    revision,
    actor.userId,
  ).run();
  if (!deleted.meta.changes)
    conflict(
      "Only a payroll run that has never been submitted can be deleted, and it must be unchanged.",
    );
  return respond({ deleted: true });
}

async function deleteFinalizedRun(
  { db, actor, now }: Context,
  run: PayrollRun,
  revision: number,
  confirmationId: unknown,
) {
  if (confirmationId !== run.id)
    conflict("Enter the full payroll run ID to confirm permanent deletion.");

  const scope = [actor.businessId, run.id, revision, actor.userId] as const;
  const guard = `r.business_id=?1 AND r.id=?2 AND r.revision=?3 AND r.finalized_at IS NOT NULL
    AND ${payrollBranchAccess("r.business_id", "r.branch_id", "?4", true)}`;
  // The delete cascades to payslips, lines, recorded payments, claims and payroll repayments.
  // Advance balances are derived from repayments. Update affected advance revisions before the cascade.
  const [, deleted] = await db.batch([
    sql(
      db,
      `UPDATE employee_salary_advance SET revision=revision+1,updated_at=?5
      WHERE business_id=?1 AND id IN (
        SELECT a.advance_id FROM payroll_run r
        JOIN payroll_payslip p ON p.business_id=r.business_id AND p.run_id=r.id
        JOIN payroll_payslip_line l ON l.business_id=p.business_id AND l.payslip_id=p.id
        JOIN employee_salary_advance_repayment a ON a.business_id=l.business_id AND a.payslip_line_id=l.id
        WHERE ${guard}
      )`,
      ...scope,
      now,
    ),
    sql(db, `DELETE FROM payroll_run AS r WHERE ${guard}`, ...scope),
  ]);
  if (!deleted.meta.changes)
    conflict("The finalized payroll changed. Reload and try again.");
  return respond({ deleted: true });
}

async function changeComponentAmounts(
  context: Context,
  changes: { payslip: PayrollPayslip; amounts: unknown }[],
) {
  const { db, actor } = context;
  const [components, { results: original }] = await Promise.all([
    readPayrollComponents(db, actor.businessId),
    sql(
      db,
      `SELECT id,payslip_id AS payslipId,source_key AS sourceKey,reason,
      CASE WHEN is_reduction=1 THEN -amount_minor ELSE amount_minor END AS amount
      FROM payroll_payslip_line WHERE business_id=? AND payslip_id IN (SELECT value FROM json_each(?))
        AND source_key LIKE 'inline/%'`,
      actor.businessId,
      JSON.stringify(changes.map(({ payslip }) => payslip.id)),
    ).all<{
      id: string;
      payslipId: string;
      sourceKey: string;
      reason: string | null;
      amount: number;
    }>(),
  ]);
  const validCodes = new Set(components.map(({ code }) => code));
  const existing = new Map(
    original.map((line) => [`${line.payslipId}/${line.sourceKey}`, line]),
  );
  const seen = new Set<string>();
  const keys: { payslipId: string; sourceKey: string }[] = [];
  const lines: DraftLine[] = [];
  for (const { payslip, amounts } of changes) {
    const updates = list(amounts, "component amounts", components.length);
    if (!updates.length) invalid("Enter at least one component amount.");
    for (const update of updates) {
      const body = object(update);
      const code = string(body.code, "payroll component", 80);
      if (code === salaryAdvanceComponentCode)
        invalid("Record salary advance repayments from Advance Salary.");
      if (isPayrollCommission(code))
        invalid(
          "Commission amounts are read-only. Use Recalculation Commission to update them from POS.",
        );
      if (code === "BASIC_SALARY")
        invalid(
          "Change basic salary on the employee profile, then recalculate it in payroll.",
        );
      const amount = integer(body.amountMinor, "component amount", 0);
      const sourceKey = `inline/${code}`;
      const key = `${payslip.id}/${sourceKey}`;
      if (!validCodes.has(code) || seen.has(key))
        invalid("Choose each payroll component only once.");
      seen.add(key);
      keys.push({ payslipId: payslip.id, sourceKey });
      const previous = existing.get(key);
      const reason =
        body.reason === undefined
          ? (previous?.reason ?? null)
          : optionalText(body.reason, "reason", 500);
      // Preserve the other detail lines. An inline line holds the difference from their total.
      const baseline =
        (payslip.componentAmounts[code] ?? 0) - (previous?.amount ?? 0);
      const change = amount - baseline;
      if (!change && !reason) continue;
      const line = componentLine(
        payslip.id,
        code,
        integer(Math.abs(change), "component adjustment", 0),
        "manual",
        reason,
      );
      lines.push({
        ...line,
        id: previous?.id ?? line.id,
        sourceKey,
        isReduction: Number(change < 0),
      });
    }
  }
  return [
    sql(
      db,
      `DELETE FROM payroll_payslip_line WHERE business_id=? AND (payslip_id,source_key) IN
        (SELECT value->>'payslipId',value->>'sourceKey' FROM json_each(?))`,
      actor.businessId,
      JSON.stringify(keys),
    ),
    ...insertLines(context, lines),
  ];
}

async function editGrid(
  context: Context,
  run: PayrollRun,
  body: Record<string, unknown>,
) {
  const revision = integer(body.revision, "payroll revision", 0);
  if (run.finalizedAt) conflict("This payroll run is finalized.");
  const payslips = await readPayslips(context, run);
  const edits = list(body.payslips, "payslip edits", payslips.length);
  if (!edits.length) invalid("Enter at least one payslip edit.");
  const remaining = new Map(payslips.map((payslip) => [payslip.id, payslip]));
  const changes = edits.map((value) => {
    const edit = object(value);
    const id = recordId(edit.payslipId, "payslip");
    const payslip = remaining.get(id);
    if (!payslip) invalid("Choose each payslip in this run only once.");
    remaining.delete(id);
    return { payslip, amounts: edit.amounts };
  });
  await writeDraft(
    context,
    run,
    revision,
    await changeComponentAmounts(context, changes),
  );
  return runDetail(context, await readRun(context, run.id));
}

async function editPayslip(
  context: Context,
  run: PayrollRun,
  payslip: PayrollPayslip,
  body: Record<string, unknown>,
) {
  const { db, actor } = context;
  const revision = integer(body.revision, "payroll revision", 0);
  if (run.finalizedAt) conflict("This payroll run is finalized.");
  let statements: D1PreparedStatement[];
  switch (body.action) {
    case "advance-repayment":
      if (!run.allowedActions?.includes("edit"))
        conflict("Return this payroll to review before editing it.");
      await repayAdvanceFromPayslip(context, payslip, revision, body);
      return updatedPayslipDetail(context, run.id, payslip.id);
    case "branch": {
      if (run.branchId) invalid("Payslips use the payroll run's branch.");
      const id = recordId(body.branchId, "payroll branch");
      const { results: staff } = await payrollEmployees(
        db,
        actor.businessId,
        run,
        payslip.employeeId,
      );
      const branch =
        staff[0] &&
        eligiblePayrollBranches(staff[0]).find((item) => item.id === id);
      if (!branch) invalid("Choose an eligible payroll branch.");
      statements = [
        sql(
          db,
          "UPDATE payroll_payslip SET branch_id=?,branch_name=? WHERE business_id=? AND id=?",
          branch.id,
          branch.name,
          actor.businessId,
          payslip.id,
        ),
      ];
      break;
    }
    case "recalculate-basic-salary":
      return recalculateBasicSalary(context, run, revision, payslip.id);
    case "component":
      statements = await changeComponentAmounts(context, [
        { payslip, amounts: [body] },
      ]);
      break;
    case "components":
      statements = await changeComponentAmounts(context, [
        { payslip, amounts: body.amounts },
      ]);
      break;
    case "reason":
    case "reasons": {
      const { results } = await sql(
        db,
        "SELECT id FROM payroll_payslip_line WHERE business_id=? AND payslip_id=? AND source<>'commission_total' AND component_code<>?",
        actor.businessId,
        payslip.id,
        salaryAdvanceComponentCode,
      ).all<{ id: string }>();
      const valid = new Set(results.map(({ id }) => id));
      const edits =
        body.action === "reason"
          ? [body]
          : list(body.reasons, "reasons", valid.size);
      if (!edits.length) invalid("Enter at least one reason change.");
      const reasons = edits.map((value) => {
        const edit = object(value);
        const lineId = recordId(edit.lineId, "payroll line");
        if (!valid.delete(lineId)) missing("Payroll line");
        const reason = optionalText(
          typeof edit.reason === "string" ? edit.reason.trim() : edit.reason,
          "reason",
          500,
        );
        return { lineId, reason };
      });
      statements = [
        sql(
          db,
          `UPDATE payroll_payslip_line AS l SET reason=j.value->>'reason',updated_at=?
          FROM json_each(?) j WHERE l.business_id=? AND l.payslip_id=? AND l.id=j.value->>'lineId' AND l.source<>'commission_total'`,
          context.now,
          JSON.stringify(reasons),
          actor.businessId,
          payslip.id,
        ),
      ];
      break;
    }
    case "add": {
      const code = recordId(body.code, "payroll component");
      const components = await readPayrollComponents(db, actor.businessId);
      if (
        !isManualPayrollComponent(code) ||
        !components.some((component) => component.code === code)
      )
        invalid("Choose a valid manual payroll component.");
      statements = insertLines(context, [
        componentLine(
          payslip.id,
          code,
          integer(body.amountMinor, "component amount", 1),
          "manual",
          string(body.reason, "reason", 500),
        ),
      ]);
      break;
    }
    case "remove": {
      const id = recordId(body.lineId, "payroll line");
      const code = await sql(
        db,
        `SELECT component_code FROM payroll_payslip_line
        WHERE business_id=?1 AND payslip_id=?2 AND id=?3
        UNION ALL SELECT t.component_code FROM payroll_payslip_line t
        JOIN payroll_commission_claim c ON c.business_id=t.business_id AND c.payslip_line_id=t.id
        WHERE t.business_id=?1 AND t.payslip_id=?2 AND t.source='commission_total' AND c.id=?3`,
        actor.businessId,
        payslip.id,
        id,
      ).first<string>("component_code");
      if (code === salaryAdvanceComponentCode)
        invalid("Remove a scheduled deduction from Advance Salary.");
      if (code === "BASIC_SALARY")
        invalid(
          "Change basic salary on the employee profile, then recalculate it in payroll.",
        );
      if (code && isPayrollCommission(code))
        invalid(
          "Commission amounts are read-only. Use Recalculation Commission to update them from POS.",
        );
      statements = [
        sql(
          db,
          `DELETE FROM payroll_payslip_line WHERE business_id=? AND payslip_id=? AND id=?
        AND source IN ('manual','refund_review')`,
          actor.businessId,
          payslip.id,
          id,
        ),
      ];
      break;
    }
    case "refund": {
      const id = recordId(body.reviewId, "commission review");
      const { results } = await payrollRefunds(
        db,
        actor.businessId,
        run.id,
        payslip.employeeId,
      );
      const refund = results.find((item) => item.id === id);
      if (!refund) conflict("This commission refund is no longer pending.");
      const deduct = boolean(body.deduct, "deduct commission");
      const line = componentLine(
        payslip.id,
        "DEDUCTION",
        deduct ? refundInPayrollCurrency(refund, payslip.currency) : 0,
        "refund_review",
        string(body.reason, "reason", 500),
      );
      statements = insertLines(context, [
        {
          ...line,
          sourceKey: refund.sourceKey,
          saleId: refund.saleId,
          saleLineId: refund.saleLineId,
          earningBranchId: refund.earningBranchId,
          earningBranchName: refund.earningBranchName,
          originalMinor: refund.originalMinor,
          originalCurrency: refund.originalCurrency,
          exchangeRate: refund.exchangeRate,
        },
      ]);
      break;
    }
    default:
      invalid("Choose a valid payroll edit.");
  }
  await writeDraft(
    context,
    run,
    revision,
    statements,
    "edit",
    typeof body.reason === "string"
      ? optionalText(body.reason, "reason", 500)
      : null,
  );
  return updatedPayslipDetail(context, run.id, payslip.id);
}

async function updatedPayslipDetail(
  context: Context,
  runId: string,
  payslipId: string,
) {
  const run = await readRun(context, runId);
  const [payslip] = await readPayslips(context, run, payslipId);
  if (!payslip) missing("Payslip");
  return payslipDetail(context, run, payslip);
}

const excludedPayrollPayslip = `EXISTS (
  SELECT 1 FROM payroll_payslip p JOIN employee e ON e.business_id=p.business_id AND e.id=p.employee_id
  WHERE p.business_id=?1 AND p.run_id=?2 AND e.allow_payroll_generation=0
)`;
const invalidBranch = `EXISTS (SELECT 1 FROM payroll_payslip p WHERE p.business_id=?1 AND p.run_id=?2 AND
  (NOT EXISTS (SELECT 1 FROM employee_branches a WHERE a.business_id=p.business_id AND a.employee_id=p.employee_id AND a.branch_id=p.branch_id)
   OR (EXISTS (SELECT 1 FROM branches b WHERE b.business_id=p.business_id AND b.id=p.branch_id AND b.is_active=0)
      AND EXISTS (SELECT 1 FROM employee_branches a JOIN branches b ON b.business_id=a.business_id AND b.id=a.branch_id AND b.is_active=1
        WHERE a.business_id=p.business_id AND a.employee_id=p.employee_id))))`;

const invalidBranchSalary = `EXISTS (
  SELECT 1 FROM payroll_run r JOIN employee e ON e.business_id=r.business_id
  LEFT JOIN payroll_payslip p ON p.business_id=r.business_id AND p.run_id=r.id AND p.employee_id=e.id
  WHERE r.business_id=?1 AND r.id=?2 AND (
    (${payrollBaseEligible})<>coalesce(p.needs_base,0) OR p.branch_id<>r.branch_id
    OR (p.needs_base=0 AND EXISTS (SELECT 1 FROM payroll_payslip_line base
        WHERE base.business_id=p.business_id AND base.payslip_id=p.id AND base.source_key='base'))
  )
)`;

async function validatePayroll(context: Context, run: PayrollRun) {
  const { db, actor } = context;
  if (
    await sql(
      db,
      `SELECT ${excludedPayrollPayslip} AS excluded`,
      actor.businessId,
      run.id,
    ).first<number>("excluded")
  )
    conflict(
      "Employee payroll eligibility changed. Recalculate commissions to refresh this draft.",
    );
  const payslips = await readPayslips(context, run);
  if (!payslips.length)
    invalid("Generate at least one payslip before submitting payroll.");
  if (
    payslips.some(({ componentAmounts }) =>
      Object.values(componentAmounts).some((amount) => amount < 0),
    )
  )
    invalid("Review negative component totals before submitting payroll.");
  if (
    payslips.some(
      (payslip) =>
        payslip.netMinor < 0 ||
        payslip.grossMinor > MAX_AMOUNT ||
        payslip.deductionMinor > MAX_AMOUNT,
    )
  )
    invalid(
      "Review payslips with deductions above earnings or totals above the amount limit.",
    );
  if (
    await sql(
      db,
      `SELECT ${run.branchId ? invalidBranchSalary : invalidBranch} AS invalid`,
      actor.businessId,
      run.id,
    ).first<number>("invalid")
  )
    conflict(
      run.branchId
        ? "Employee payroll eligibility changed. Recalculate commissions to refresh this draft."
        : "Select an eligible branch for each payslip before submitting payroll.",
    );
}

function verifyPayrollSources({ db, actor }: Context, run: PayrollRun) {
  // Compare the draft against live POS rows inside the transaction that advances its status.
  const stale = `WITH expected AS (${eligibleCommissionSelect}), saved AS (
    SELECT ${commissionKey("c")} AS sourceKey,c.employee_id AS employeeId,c.sale_id AS saleId,
      c.original_minor AS originalMinor,c.original_currency AS originalCurrency,
      c.exchange_rate AS exchangeRate,c.earning_branch_id AS earningBranchId
    FROM (${runCommissionLines}) t JOIN payroll_commission_claim c ON c.business_id=?1 AND c.payslip_line_id=t.id
  ), snapshot AS (SELECT sourceKey,employeeId,saleId,originalMinor,originalCurrency,exchangeRate,earningBranchId FROM expected),
  inconsistentTotals AS (
    SELECT 1 FROM payroll_payslip_line t JOIN payroll_payslip p ON p.business_id=t.business_id AND p.id=t.payslip_id
    WHERE p.business_id=?1 AND p.run_id=?2 AND t.source='commission_total' AND
      (CASE WHEN t.is_reduction=1 THEN -t.amount_minor ELSE t.amount_minor END)<>
      t.legacy_commission_minor+(SELECT coalesce(sum(c.amount_minor),0) FROM payroll_commission_claim c
        WHERE c.business_id=t.business_id AND c.payslip_line_id=t.id)
  )
  SELECT EXISTS (SELECT * FROM snapshot EXCEPT SELECT * FROM saved)
    OR EXISTS (SELECT * FROM saved EXCEPT SELECT * FROM snapshot)
    OR EXISTS (SELECT 1 FROM inconsistentTotals)
    OR ${excludedPayrollPayslip}
    OR ${run.branchId ? invalidBranchSalary : invalidBranch}`;
  return sql(
    db,
    `UPDATE payroll_run SET revision=CASE WHEN (${stale}) THEN NULL ELSE revision END
    WHERE business_id=?1 AND id=?2`,
    actor.businessId,
    run.id,
  );
}

async function submitRun(
  context: Context,
  run: PayrollRun,
  revision: number,
  note: string | null,
) {
  const { db, actor, now } = context;
  if (run.finalizedAt) conflict("This payroll run is finalized.");
  if (run.approvedAt) conflict("This payroll run is already approved.");
  if (run.submittedAt && revision === run.revision)
    return runDetail(context, run);
  await validatePayroll(context, run);
  await writeDraft(
    context,
    run,
    revision,
    [
      verifyPayrollSources(context, run),
      sql(
        db,
        `UPDATE payroll_run SET submitted_at=?,submitted_by=?,submitted_revision=revision,changes_requested=0
      WHERE business_id=? AND id=?`,
        now,
        actor.userId,
        actor.businessId,
        run.id,
      ),
    ],
    "submit",
    note,
    { trackChanges: false },
  );
  return runDetail(context, await readRun(context, run.id));
}

async function approveRun(
  context: Context,
  run: PayrollRun,
  revision: number,
  note: string | null,
) {
  const { db, actor, now } = context;
  if (run.finalizedAt) conflict("This payroll run is finalized.");
  if (run.approvedAt && revision === run.revision)
    return runDetail(context, run);
  if (!run.submittedAt) conflict("Submit this payroll run before approving.");
  await validatePayroll(context, run);
  await writeDraft(
    context,
    run,
    revision,
    [
      verifyPayrollSources(context, run),
      sql(
        db,
        `UPDATE payroll_run SET approved_at=?,approved_by=?,approved_revision=revision,submitted_revision=revision
      WHERE business_id=? AND id=?`,
        now,
        actor.userId,
        actor.businessId,
        run.id,
      ),
    ],
    "approve",
    note,
    { draft: false, ownerOnly: true, trackChanges: false },
  );
  return runDetail(context, await readRun(context, run.id));
}

function requirePayrollOwner({ actor }: Context) {
  if (actor.role !== "owner")
    throw new PosError(
      403,
      "FORBIDDEN",
      "Only an owner can perform this payroll action.",
    );
}

async function returnRun(
  context: Context,
  run: PayrollRun,
  revision: number,
  action: "withdraw" | "request-changes" | "revoke-approval",
  note: string,
) {
  const { db, actor } = context;
  if (
    action === "withdraw" &&
    run.status === "pending" &&
    !run.allowedActions?.includes(action)
  )
    throw new PosError(
      403,
      "FORBIDDEN",
      "Only the submitter or an owner can withdraw this payroll.",
    );
  if (!run.allowedActions?.includes(action))
    conflict("This payroll is no longer at the required review step.");
  await writeDraft(
    context,
    run,
    revision,
    [
      sql(
        db,
        `UPDATE payroll_run SET submitted_revision=NULL,approved_revision=NULL,changes_requested=?
      WHERE business_id=? AND id=?`,
        action === "withdraw" ? 0 : 1,
        actor.businessId,
        run.id,
      ),
    ],
    action,
    note,
    { draft: false, ownerOnly: action !== "withdraw", trackChanges: false },
  );
  return runDetail(context, await readRun(context, run.id));
}

async function finalizeRun(
  context: Context,
  run: PayrollRun,
  revision: number,
) {
  const { db, actor, now } = context;
  if (run.finalizedAt) return runDetail(context, run);
  if (!run.approvedAt) conflict("Approve this payroll run before finalizing.");
  await writeDraft(
    context,
    run,
    revision,
    [
      verifyPayrollSources(context, run),
      sql(
        db,
        `UPDATE payroll_commission_claim SET issued_at=?3 WHERE business_id=?1 AND issued_at IS NULL
          AND payslip_line_id IN (SELECT id FROM (${runCommissionLines}))`,
        actor.businessId,
        run.id,
        now,
      ),
      sql(
        db,
        `WITH totals AS (${payslipTotals}) UPDATE payroll_payslip AS p
      SET (gross_minor,deduction_minor,net_minor)=(SELECT gross,deductions,gross-deductions FROM totals WHERE payslipId=p.id)
      WHERE p.business_id=?1 AND p.run_id=?2`,
        actor.businessId,
        run.id,
      ),
      sql(
        db,
        `UPDATE payroll_payslip_line SET claimed_at=? WHERE business_id=? AND source='refund_review'
      AND payslip_id IN (SELECT id FROM payroll_payslip WHERE business_id=? AND run_id=?)`,
        now,
        actor.businessId,
        actor.businessId,
        run.id,
      ),
      sql(
        db,
        "UPDATE payroll_run SET finalized_at=?,finalized_by=? WHERE business_id=? AND id=?",
        now,
        actor.userId,
        actor.businessId,
        run.id,
      ),
    ],
    "finalize",
    null,
    { draft: false, ownerOnly: true, trackChanges: false },
  );
  return runDetail(context, await readRun(context, run.id));
}

async function recordPayment(
  context: Context,
  run: PayrollRun,
  payslip: PayrollPayslip,
  body: Record<string, unknown>,
) {
  if (!run.finalizedAt || payslip.netMinor <= 0)
    invalid("Record payment for a finalized payslip with a balance due.");
  await savePayrollPayments(context, run, [payslip.id], body);
  const [updated] = await readPayslips(context, run, payslip.id);
  return payslipDetail(context, run, updated);
}

async function savePayrollPayments(
  { db, actor, now }: Context,
  run: PayrollRun,
  payslipIds: string[],
  body: Record<string, unknown>,
) {
  const paidOn = typeof body.paidOn === "string" ? body.paidOn : "";
  if (
    !validBookingDate(paidOn) ||
    paidOn > bookingDateAt(Date.parse(now), run.timezone)
  )
    invalid("Enter a valid payment date.");
  const method = choice(body.method, "payment method", [
    "cash",
    "bank_transfer",
    "other",
  ]);
  const reference = optionalText(body.reference, "payment reference", 200);
  const scope = `WITH requested AS (SELECT value AS id FROM json_each(?1)), eligible AS (
    SELECT p.business_id,p.id,p.branch_id,p.net_minor,pay.paid_on
    FROM requested j JOIN payroll_payslip p ON p.business_id=?2 AND p.run_id=?3 AND p.id=j.id
    JOIN payroll_run r ON r.business_id=p.business_id AND r.id=p.run_id
    LEFT JOIN payroll_payment pay ON pay.business_id=p.business_id AND pay.payslip_id=p.id
    WHERE r.finalized_at IS NOT NULL AND r.cancelled_at IS NULL AND p.net_minor>0
      AND EXISTS (SELECT 1 FROM memberships m WHERE m.business_id=p.business_id AND m.user_id=?4 AND m.role='owner')
      AND (pay.paid_on IS NULL OR (pay.paid_on=?5 AND pay.method=?6 AND pay.reference IS ?7))
  )`;
  const bindings = [
    JSON.stringify(payslipIds),
    actor.businessId,
    run.id,
    actor.userId,
    paidOn,
    method,
    reference,
  ] as const;
  // One statement records the entire selection. Matching payments make retries safe.
  const saved = await sql(
    db,
    `${scope} INSERT INTO payroll_payment
    (business_id,payslip_id,branch_id,amount_minor,paid_on,method,reference,recorded_at,recorded_by)
    SELECT business_id,id,branch_id,net_minor,?5,?6,?7,?8,?4 FROM eligible
    WHERE paid_on IS NULL AND (SELECT count(*) FROM eligible)=(SELECT count(*) FROM requested)`,
    ...bindings,
    now,
  ).run();
  if (!saved.meta.changes) {
    const recorded = await sql(
      db,
      `${scope} SELECT count(*) AS count FROM eligible WHERE paid_on IS NOT NULL`,
      ...bindings,
    ).first<number>("count");
    if (recorded !== payslipIds.length)
      conflict(
        payslipIds.length === 1
          ? "Payment was already recorded or your access changed."
          : "Some selected payslips are unavailable for payment. Refresh payroll and try again.",
      );
  }
}

async function printData(context: Context, run: PayrollRun, url: URL) {
  const { db, actor } = context;
  const type = choice(url.searchParams.get("type"), "report type", [
    "register",
    "acknowledgment",
  ] as const);
  if (type === "acknowledgment") {
    requirePayrollOwner(context);
    if (run.status !== "finalized")
      conflict("Finalize payroll before printing payment acknowledgments.");
  }
  if (url.searchParams.get("revision") !== String(run.revision))
    conflict("Payroll changed. Reload the run before printing.");
  const [payslips, components, names, payments] = await Promise.all([
    readPayslips(context, run),
    readPayrollComponents(db, actor.businessId),
    sql(
      db,
      `SELECT b.name AS businessName,
      CASE WHEN r.submitted_revision=r.revision OR r.finalized_at IS NOT NULL
        THEN coalesce(submitter.display_name,creator.display_name) ELSE creator.display_name END AS preparedBy,
      CASE WHEN r.approved_revision=r.revision OR r.finalized_at IS NOT NULL THEN approver.display_name END AS approvedBy
      FROM payroll_run r JOIN businesses b ON b.id=r.business_id
      LEFT JOIN users creator ON creator.id=r.created_by
      LEFT JOIN users submitter ON submitter.id=r.submitted_by
      LEFT JOIN users approver ON approver.id=r.approved_by
      WHERE r.business_id=? AND r.id=?`,
      actor.businessId,
      run.id,
    ).first<
      Pick<PayrollPrintData, "businessName" | "preparedBy" | "approvedBy">
    >(),
    type === "acknowledgment"
      ? sql(
          db,
          `SELECT ${paymentColumns},payslip_id AS payslipId FROM payroll_payment
      WHERE business_id=?1 AND payslip_id IN (SELECT id FROM payroll_payslip WHERE business_id=?1 AND run_id=?2)`,
          actor.businessId,
          run.id,
        ).all<PayrollPayment & { payslipId: string }>()
      : null,
  ]);
  if (!names || (await readRun(context, run.id)).revision !== run.revision)
    conflict("Payroll changed. Reload the run before printing.");
  const byPayslip = new Map(
    payments?.results.map(({ payslipId, ...payment }) => [payslipId, payment]),
  );
  return respond({
    run,
    components,
    ...names,
    payslips: payslips
      .filter((payslip) => type === "register" || payslip.netMinor > 0)
      .map((payslip) => ({
        ...payslip,
        payment: byPayslip.get(payslip.id) ?? null,
      })),
  } satisfies PayrollPrintData);
}

const runRoute =
  /^\/([a-zA-Z0-9_-]{1,80})(?:\/(refresh|recalculate-basic-salary|recalculate-salary-deductions|submit|withdraw|request-changes|approve|revoke-approval|finalize|cancel|components|approval-recipients|attendance|history|print-data|payments)|\/payslips\/([a-zA-Z0-9_-]{1,80})(\/payment|\/attendance|\/commissions)?)?$/;

export const isPayrollPath = (path: string) =>
  path === payrollEndpoint || path.startsWith(`${payrollEndpoint}/`);

export async function adminPayroll(
  request: Request,
  url: URL,
  db: D1Database,
  actor: AttendanceActor,
  readOnly: boolean,
) {
  if (!(await canPreparePayroll(db, actor)))
    throw new PosError(403, "FORBIDDEN", "Payroll access is required.");
  const context = { db, actor, now: new Date().toISOString() };
  const method = request.method;
  if (method !== "GET" && readOnly)
    throw new PosError(402, "SUBSCRIPTION_EXPIRED", "Payroll is read-only.");
  const suffix = url.pathname.slice(payrollEndpoint.length);
  if (method === "GET" && url.pathname === payrollOverviewEndpoint)
    return employeePayrollOverview(db, actor, url, context.now);
  if (!suffix && method === "GET") return listRuns(context, url);
  if (!suffix && method === "POST")
    return createRun(context, await bodyOf(request));
  const route = suffix.match(runRoute);
  if (!route) missing("Payroll resource");
  const run = await readRun(context, route[1]);
  const action = route[2];
  const attendanceContext = { db, raw: db, actor, readOnly };
  if (action === "history") {
    if (method !== "GET") return respond({ error: "Method not allowed" }, 405);
    const history = await sql(
      db,
      `SELECT r.history_json FROM payroll_run r WHERE r.business_id=?1 AND r.id=?2
      AND ${payrollBranchAccess("r.business_id", "r.branch_id", "?3")}`,
      actor.businessId,
      run.id,
      actor.userId,
    ).first<string>("history_json");
    if (!history) missing("Payroll run");
    return respond({ history: JSON.parse(history) as PayrollHistoryEvent[] });
  }
  if (action === "print-data") {
    if (method !== "GET") return respond({ error: "Method not allowed" }, 405);
    return printData(context, run, url);
  }
  if (action === "attendance") {
    if (method !== "GET") return respond({ error: "Method not allowed" }, 405);
    return payrollAttendanceCounts(attendanceContext, run);
  }
  if (method === "DELETE" && !action && !route[3]) {
    requirePayrollOwner(context);
    const body = await bodyOf(request);
    const revision = integer(body.revision, "payroll revision", 0);
    return run.finalizedAt
      ? deleteFinalizedRun(context, run, revision, body.confirmationId)
      : deleteRun(context, run, revision);
  }
  if (run.cancelledAt && method !== "GET" && action !== "cancel")
    conflict("This payroll run is cancelled.");
  if (action === "approval-recipients") {
    if (method !== "GET") return respond({ error: "Method not allowed" }, 405);
    const { results } = await sql(
      db,
      `SELECT u.display_name AS name,u.email
      FROM memberships m JOIN users u ON u.id=m.user_id
      WHERE m.business_id=? AND m.role='owner' AND trim(u.email)<>'' ORDER BY u.display_name,u.email`,
      actor.businessId,
    ).all<PayrollApprovalRecipient>();
    return respond({ owners: results });
  }
  if (action === "components" && method === "PATCH")
    return editGrid(context, run, await bodyOf(request, 1_000_000));
  if (action === "payments" && (method === "POST" || method === "DELETE")) {
    requirePayrollOwner(context);
    if (!run.finalizedAt) invalid("Record payment for finalized payslips.");
    const body = await bodyOf(request, 1_000_000);
    const payslipIds = list(body.payslipIds, "payslips", 10_000).map((id) =>
      recordId(id, "payslip"),
    );
    if (!payslipIds.length || new Set(payslipIds).size !== payslipIds.length)
      invalid("Select one or more different payslips.");
    if (method === "DELETE") await cancelPayrollPayments(context, run, payslipIds, body);
    else await savePayrollPayments(context, run, payslipIds, body);
    return runDetail(context, await readRun(context, run.id));
  }
  if (action && action !== "components" && method === "POST") {
    if (
      [
        "approve",
        "request-changes",
        "revoke-approval",
        "finalize",
        "cancel",
      ].includes(action)
    )
      requirePayrollOwner(context);
    const body = await bodyOf(request);
    const revision = integer(body.revision, "payroll revision", 0);
    if (action === "cancel") {
      if (run.cancelledAt) return runDetail(context, run);
      return cancelRun(
        context,
        run,
        revision,
        string(body.note, "cancellation note", 1000),
      );
    }
    if (action === "refresh") return refreshRun(context, run, revision);
    if (action === "recalculate-basic-salary")
      return recalculateBasicSalary(context, run, revision);
    if (action === "recalculate-salary-deductions") {
      await writeDraft(
        context,
        run,
        revision,
        calculatePayrollAdvanceDeductions(context, run.id),
        "recalculate-salary-deductions",
      );
      return runDetail(context, await readRun(context, run.id));
    }
    if (action === "submit")
      return submitRun(
        context,
        run,
        revision,
        optionalText(body.note, "note", 1000),
      );
    if (action === "approve")
      return approveRun(
        context,
        run,
        revision,
        optionalText(body.note, "note", 1000),
      );
    if (
      action === "withdraw" ||
      action === "request-changes" ||
      action === "revoke-approval"
    )
      return returnRun(
        context,
        run,
        revision,
        action,
        string(body.note, "review note", 1000),
      );
    if (action === "finalize") return finalizeRun(context, run, revision);
  }
  if (route[3]) {
    const [payslip] = await readPayslips(context, run, route[3]);
    if (!payslip) missing("Payslip");
    if (!route[4] && method === "GET")
      return payslipDetail(context, run, payslip);
    if (!route[4] && method === "PATCH")
      return editPayslip(context, run, payslip, await bodyOf(request));
    if (route[4] === "/attendance" && method === "GET")
      return payrollAttendanceMonth(attendanceContext, run, payslip);
    if (route[4] === "/commissions" && method === "GET") {
      const code = choice(
        url.searchParams.get("code"),
        "commission type",
        payrollCommissionCodes,
      );
      return respond(
        await payslipCommissionDetails(
          db,
          actor.businessId,
          payslip,
          code,
          pagination(url),
        ),
      );
    }
    if (route[4] === "/payment" && method === "POST") {
      requirePayrollOwner(context);
      return recordPayment(context, run, payslip, await bodyOf(request));
    }
    if (route[4] === "/payment" && method === "DELETE") {
      requirePayrollOwner(context);
      await cancelPayrollPayments(context, run, [payslip.id], await bodyOf(request));
      const updatedRun = await readRun(context, run.id);
      const [updated] = await readPayslips(context, updatedRun, payslip.id);
      return payslipDetail(context, updatedRun, updated);
    }
  } else if (!route[2] && method === "GET") return runDetail(context, run);
  return respond({ error: "Method not allowed" }, 405);
}
