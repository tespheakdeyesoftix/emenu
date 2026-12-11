import {
  salaryAdvanceComponentCode,
  salaryAdvanceEndpoint,
  type AdvancePayrollChoice,
  type AdvanceRepayment,
  type PayslipAdvanceOption,
  type SalaryAdvance,
  type SalaryAdvanceDetail,
  type SalaryAdvanceOptions,
} from "../../../shared/employeeSalaryAdvance";
import type {
  PayrollCurrency,
  PayrollPayslip,
  PayrollRun,
} from "../../../shared/employeePayroll";
import {
  attendancePage,
  dateValue,
  type AttendanceActor,
} from "./attendanceAccess";
import { seedPayrollComponents } from "./payrollComponents";
import {
  payrollHistoryEntry,
  payrollSnapshot,
  payrollWriteGuard,
  unlockedPayroll,
} from "./payrollWorkflow";
import {
  bodyOf,
  choice,
  conflict,
  integer,
  invalid,
  missing,
  newId,
  optionalText,
  PosError,
  recordId,
  respond,
  sql,
} from "./posApiCore";

type Context = { db: D1Database; actor: AttendanceActor; now: string };

export const isSalaryAdvancePath = (path: string) =>
  path === salaryAdvanceEndpoint ||
  path.startsWith(`${salaryAdvanceEndpoint}/`);

const advanceSelect = `SELECT a.id,a.employee_id AS employeeId,e.employee_name AS employeeName,e.employee_code AS employeeCode,
  a.branch_id AS branchId,b.name AS branchName,a.currency,a.amount_minor AS amountMinor,a.advanced_on AS advancedOn,a.reason,a.revision,
  a.payment_type_id AS paymentTypeId,a.payment_type_name AS paymentTypeName,
  coalesce((SELECT sum(r.amount_minor) FROM employee_salary_advance_repayment_status r
    WHERE r.business_id=a.business_id AND r.advance_id=a.id AND r.status='paid'),0) AS paidMinor,
  coalesce((SELECT sum(r.amount_minor) FROM employee_salary_advance_repayment_status r
    WHERE r.business_id=a.business_id AND r.advance_id=a.id AND r.status='scheduled'),0) AS scheduledMinor
  FROM employee_salary_advance a JOIN employee e ON e.business_id=a.business_id AND e.id=a.employee_id
  JOIN branches b ON b.business_id=a.business_id AND b.id=a.branch_id WHERE a.business_id=?1`;

async function readAdvance({ db, actor }: Context, id: string) {
  const advance = await sql(
    db,
    `${advanceSelect} AND a.id=?2`,
    actor.businessId,
    id,
  ).first<SalaryAdvance>();
  if (!advance) missing("Salary advance");
  return advance;
}

export async function outstandingPayslipAdvances(
  { db, actor }: Context,
  run: PayrollRun,
  payslip: PayrollPayslip,
) {
  const { results } = await sql(
    db,
    `WITH advances AS (${advanceSelect}
    AND a.employee_id=?2 AND a.currency=?3 AND a.advanced_on<?4 AND (?5 IS NULL OR a.branch_id=?5))
    SELECT id,advancedOn,branchName,reason,revision,scheduledMinor,amountMinor-paidMinor AS remainingMinor
    FROM advances WHERE amountMinor>paidMinor+scheduledMinor ORDER BY advancedOn,id`,
    actor.businessId,
    payslip.employeeId,
    payslip.currency,
    run.periodEnd,
    actor.role === "owner" ? null : payslip.branchId,
  ).all<PayslipAdvanceOption>();
  return results;
}

async function listAdvances({ db, actor }: Context, url: URL) {
  const { limit, offset, search } = attendancePage(url);
  const branch = url.searchParams.get("branchId") || null;
  const status = choice(
    url.searchParams.get("status") || "all",
    "advance status",
    ["all", "open", "paid"],
  );
  const from = url.searchParams.get("from");
  const to = url.searchParams.get("to");
  if (from) dateValue(from, "start date");
  if (to) dateValue(to, "end date");
  if (from && to && from > to) invalid("Choose a date range in order.");
  const filter = `WITH advances AS (${advanceSelect}) SELECT %s FROM advances
    WHERE (employeeName LIKE ?2 ESCAPE '\\' OR employeeCode LIKE ?2 ESCAPE '\\' OR reason LIKE ?2 ESCAPE '\\')
    AND (?3 IS NULL OR branchId=?3) AND (?4 IS NULL OR advancedOn>=?4) AND (?5 IS NULL OR advancedOn<=?5)
    AND (?6='all' OR (?6='paid' AND paidMinor=amountMinor) OR (?6='open' AND paidMinor<amountMinor))`;
  const args = [
    actor.businessId,
    search,
    branch,
    from || null,
    to || null,
    status,
  ] as const;
  const [rows, total] = await Promise.all([
    sql(
      db,
      `${filter.replace("%s", "*")} ORDER BY advancedOn DESC,id DESC LIMIT ?7 OFFSET ?8`,
      ...args,
      limit,
      offset,
    ).all<SalaryAdvance>(),
    sql(db, filter.replace("%s", "count(*) AS total"), ...args).first<number>(
      "total",
    ),
  ]);
  return respond({ advances: rows.results, total: total ?? 0 });
}

const paymentTypeSelect = `SELECT id,name,currency,kind,payment_type_group AS paymentGroup FROM pos_payment_types
  WHERE business_id=?1 AND coalesce(payment_type_group,'') NOT IN ('On Account','FOC')`;

async function businessCurrency({ db, actor }: Context) {
  const currency = await sql(
    db,
    "SELECT currency FROM businesses WHERE id=?",
    actor.businessId,
  ).first<PayrollCurrency>("currency");
  if (!currency) missing("Business currency");
  return currency;
}

async function payoutType(
  { db, actor }: Context,
  value: unknown,
  currency: PayrollCurrency,
) {
  const id = recordId(value, "payment type");
  const type = await sql(
    db,
    `${paymentTypeSelect} AND id=?2 AND (currency IS NULL OR currency=?3)`,
    actor.businessId,
    id,
    currency,
  ).first<{
    id: string;
    name: string;
    kind: string;
    paymentGroup: string | null;
  }>();
  if (!type) invalid("Choose a payment type for this business and currency.");
  return type;
}

async function options(context: Context) {
  const { db, actor } = context;
  const [branches, employees, currency, paymentTypes] = await Promise.all([
    sql(
      db,
      "SELECT id,name,is_active AS isActive FROM branches WHERE business_id=? ORDER BY name COLLATE NOCASE,id",
      actor.businessId,
    ).all<SalaryAdvanceOptions["branches"][number]>(),
    sql(
      db,
      `SELECT e.id,e.employee_name AS name,e.employee_code AS code,e.primary_branch_id AS primaryBranchId,
      (SELECT json_group_array(a.branch_id) FROM employee_branches a JOIN branches b
        ON b.business_id=a.business_id AND b.id=a.branch_id AND b.is_active=1
        WHERE a.business_id=e.business_id AND a.employee_id=e.id) AS branchesJson
      FROM employee e WHERE e.business_id=? AND e.status='active' ORDER BY e.employee_name COLLATE NOCASE,e.id`,
      actor.businessId,
    ).all<
      Omit<SalaryAdvanceOptions["employees"][number], "branchIds"> & {
        branchesJson: string;
      }
    >(),
    businessCurrency(context),
    sql(
      db,
      `${paymentTypeSelect} ORDER BY name COLLATE NOCASE,id`,
      actor.businessId,
    ).all<SalaryAdvanceOptions["paymentTypes"][number]>(),
  ]);
  return respond({
    currency,
    paymentTypes: paymentTypes.results.map(({ id, name, currency }) => ({
      id,
      name,
      currency,
    })),
    branches: branches.results,
    employees: employees.results
      .map(({ branchesJson, ...employee }) => ({
        ...employee,
        branchIds: JSON.parse(branchesJson) as string[],
      }))
      .filter((employee) => employee.branchIds.length),
  } satisfies SalaryAdvanceOptions);
}

const eligibleBranch = `SELECT a.branch_id AS id,e.primary_branch_id AS primaryBranchId FROM employee_branches a
  JOIN branches b ON b.business_id=a.business_id AND b.id=a.branch_id AND b.is_active=1
  JOIN employee e ON e.business_id=a.business_id AND e.id=a.employee_id AND e.status='active'
  WHERE a.business_id=?1 AND a.employee_id=?2`;

async function saveAdvance(
  context: Context,
  body: Record<string, unknown>,
  advance?: SalaryAdvance,
) {
  const { db, actor, now } = context;
  const employeeId = recordId(body.employeeId, "employee");
  const advancedOn = dateValue(body.advancedOn, "advance date");
  const currency = advance?.currency ?? (await businessCurrency(context));
  if (
    !advance &&
    body.expectedCurrency !== undefined &&
    body.expectedCurrency !== currency
  )
    conflict(
      "The business currency changed. Reload before recording this advance.",
    );
  const amount = integer(body.amountMinor, "advance amount", 1);
  const reason = optionalText(body.reason, "reason", 500);
  let branchId: string;
  if (
    advance &&
    employeeId === advance.employeeId &&
    (!body.branchId || body.branchId === advance.branchId)
  ) {
    branchId = advance.branchId;
  } else {
    const { results } = await sql(
      db,
      eligibleBranch,
      actor.businessId,
      employeeId,
    ).all<{ id: string; primaryBranchId: string }>();
    const defaultBranch =
      results.length === 1
        ? results[0]
        : results.find(({ id, primaryBranchId }) => id === primaryBranchId);
    branchId =
      !body.branchId && defaultBranch
        ? defaultBranch.id
        : recordId(body.branchId, "branch");
    if (!results.some(({ id }) => id === branchId))
      invalid("Choose an active branch assigned to this employee.");
  }
  const paymentType =
    advance &&
    (!body.paymentTypeId || body.paymentTypeId === advance.paymentTypeId)
      ? { id: advance.paymentTypeId, name: advance.paymentTypeName }
      : await payoutType(context, body.paymentTypeId, currency);
  const id = advance?.id ?? newId("advance");
  if (!advance) {
    await sql(
      db,
      `INSERT INTO employee_salary_advance
      (business_id,id,employee_id,branch_id,currency,amount_minor,advanced_on,reason,created_at,updated_at,created_by,payment_type_id,payment_type_name)
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)`,
      actor.businessId,
      id,
      employeeId,
      branchId,
      currency,
      amount,
      advancedOn,
      reason,
      now,
      now,
      actor.userId,
      paymentType.id,
      paymentType.name,
    ).run();
  } else {
    const revision = integer(body.revision, "advance revision", 0);
    const sameDetails =
      employeeId === advance.employeeId &&
      branchId === advance.branchId &&
      amount === advance.amountMinor &&
      advancedOn === advance.advancedOn &&
      (advance.paymentTypeId === null ||
        paymentType.id === advance.paymentTypeId);
    const updated = await sql(
      db,
      `UPDATE employee_salary_advance AS a SET employee_id=?,branch_id=?,amount_minor=?,advanced_on=?,reason=?,payment_type_id=?,payment_type_name=?,
      updated_at=?,revision=revision+1 WHERE a.business_id=? AND a.id=? AND a.revision=? AND (? OR NOT EXISTS (
        SELECT 1 FROM employee_salary_advance_repayment r WHERE r.business_id=a.business_id AND r.advance_id=a.id))`,
      employeeId,
      branchId,
      amount,
      advancedOn,
      reason,
      paymentType.id,
      paymentType.name,
      now,
      actor.businessId,
      id,
      revision,
      Number(sameDetails),
    ).run();
    if (!updated.meta.changes)
      conflict(
        "This advance has changed or has repayments. Reload and check the details.",
      );
  }
  return respond(await readAdvance(context, id), advance ? 200 : 201);
}

type PayrollChoice = AdvancePayrollChoice & {
  runId: string;
  runRevision: number;
};
type Repayment = AdvanceRepayment & {
  runRevision: number | null;
  payslipLineId: string | null;
};

async function payrollChoices({ db, actor }: Context, advance: SalaryAdvance) {
  const { results } = await sql(
    db,
    `SELECT p.id AS payslipId,r.id AS runId,r.revision AS runRevision,
    r.period_start AS periodStart,r.period_end AS periodEnd,p.branch_name AS branchName,
    coalesce((SELECT sum(l.amount_minor*(CASE WHEN l.direction='earning' THEN 1 ELSE -1 END)*(CASE WHEN l.is_reduction=1 THEN -1 ELSE 1 END))
      FROM payroll_payslip_line l WHERE l.business_id=p.business_id AND l.payslip_id=p.id),0) AS netMinor
    FROM payroll_payslip p JOIN payroll_run r ON r.business_id=p.business_id AND r.id=p.run_id
    WHERE p.business_id=? AND p.employee_id=? AND p.currency=? AND r.period_end>? AND r.finalized_at IS NULL AND r.cancelled_at IS NULL
    AND ${unlockedPayroll("r")}
    ORDER BY r.period_start DESC,p.branch_name COLLATE NOCASE,p.id`,
    actor.businessId,
    advance.employeeId,
    advance.currency,
    advance.advancedOn,
  ).all<PayrollChoice>();
  return results.filter(({ netMinor }) => netMinor > 0);
}

function readRepayments({ db, actor }: Context, advance: SalaryAdvance) {
  return sql(
    db,
    `SELECT id,amount_minor AS amountMinor,method,status,paid_on AS paidOn,reference,
      payment_type_id AS paymentTypeId,payment_type_name AS paymentTypeName,
      run_id AS runId,period_start AS periodStart,run_revision AS runRevision,payslip_line_id AS payslipLineId
    FROM employee_salary_advance_repayment_status WHERE business_id=? AND advance_id=? ORDER BY recorded_at DESC,id`,
    actor.businessId,
    advance.id,
  ).all<Repayment>();
}

async function advanceDetail(context: Context, advance: SalaryAdvance) {
  const [repayments, payroll] = await Promise.all([
    readRepayments(context, advance),
    advance.paidMinor + advance.scheduledMinor < advance.amountMinor
      ? payrollChoices(context, advance)
      : [],
  ]);
  return respond({
    advance,
    repayments: repayments.results,
    payroll,
  } satisfies SalaryAdvanceDetail);
}

async function applyRepayment(
  context: Context,
  advance: SalaryAdvance,
  rev: unknown,
  statements: D1PreparedStatement[],
) {
  const { db, actor, now } = context;
  const revision = integer(rev, "advance revision", 0);
  try {
    await db.batch([
      sql(
        db,
        `UPDATE employee_salary_advance SET updated_at=?,revision=CASE WHEN revision=? THEN revision+1 ELSE NULL END
        WHERE business_id=? AND id=?`,
        now,
        revision,
        actor.businessId,
        advance.id,
      ),
      ...statements,
    ]);
  } catch (error) {
    const message = String(error);
    if (message.includes("ADVANCE_REPAYMENT_LIMIT"))
      conflict("The repayment exceeds the available advance balance.");
    if (
      message.includes(".revision") ||
      message.includes("FOREIGN KEY constraint")
    )
      conflict("The advance or payroll changed. Reload and try again.");
    throw error;
  }
}

async function repay(
  context: Context,
  advance: SalaryAdvance,
  body: Record<string, unknown>,
  expectedPayrollRevision?: number,
) {
  const { db, actor, now } = context;
  let method = choice(body.method, "repayment method", [
    "direct",
    "cash",
    "bank_transfer",
    "other",
    "payroll",
  ]);
  const amount = integer(body.amountMinor, "repayment amount", 1);
  if (amount > advance.amountMinor - advance.paidMinor - advance.scheduledMinor)
    invalid("The repayment exceeds the available advance balance.");
  const reference = optionalText(body.reference, "reference", 200);
  const repaymentId = newId("advpayment");
  const statements: D1PreparedStatement[] = [];
  let lineId = null;
  let paidOn = null;
  let paymentType = null;
  if (method === "payroll") {
    const payslipId = recordId(body.payslipId, "payslip");
    const payroll = (await payrollChoices(context, advance)).find(
      (p) => p.payslipId === payslipId,
    );
    if (!payroll)
      conflict(
        "Choose an available payroll run for this employee and currency.",
      );
    if (amount > payroll.netMinor)
      invalid("The deduction exceeds the payslip’s available net pay.");
    lineId = newId("payline");
    statements.push(
      payrollWriteGuard(
        context,
        payroll.runId,
        expectedPayrollRevision ?? payroll.runRevision,
      ),
      seedPayrollComponents(db, actor.businessId),
      sql(
        db,
        `INSERT INTO payroll_payslip_line
        (id,business_id,payslip_id,component_code,label,direction,amount_minor,reason,source,source_key,created_by,updated_at)
        SELECT ?,c.business_id,?,c.code,c.label,c.direction,?,?,'manual',?,?,? FROM payroll_component c
        WHERE c.business_id=? AND c.code=?`,
        lineId,
        payslipId,
        amount,
        reference ?? advance.reason,
        `advance/${repaymentId}`,
        actor.userId,
        now,
        actor.businessId,
        salaryAdvanceComponentCode,
      ),
      payrollHistoryEntry(
        context,
        payroll.runId,
        "advance-repayment",
        reference,
        (await payrollSnapshot(context, payroll.runId)) ?? "[]",
      ),
    );
  } else {
    paymentType = await payoutType(
      context,
      body.paymentTypeId,
      advance.currency,
    );
    method =
      paymentType.kind === "cash"
        ? "cash"
        : paymentType.paymentGroup === "Bank"
          ? "bank_transfer"
          : "other";
    paidOn = dateValue(body.paidOn, "repayment date");
    if (paidOn < advance.advancedOn)
      invalid("Use a repayment date on or after the advance date.");
  }
  statements.push(
    sql(
      db,
      `INSERT INTO employee_salary_advance_repayment
    (id,business_id,advance_id,amount_minor,method,paid_on,reference,payslip_line_id,recorded_by,recorded_at,payment_type_id,payment_type_name)
    VALUES (?,?,?,?,?,?,?,?,?,?,?,?)`,
      repaymentId,
      actor.businessId,
      advance.id,
      amount,
      method,
      paidOn,
      reference,
      lineId,
      actor.userId,
      now,
      paymentType?.id ?? null,
      paymentType?.name ?? null,
    ),
  );
  await applyRepayment(context, advance, body.revision, statements);
}

export async function repayAdvanceFromPayslip(
  context: Context,
  payslip: PayrollPayslip,
  revision: number,
  body: Record<string, unknown>,
) {
  const advance = await readAdvance(
    context,
    recordId(body.advanceId, "salary advance"),
  );
  if (
    advance.employeeId !== payslip.employeeId ||
    advance.currency !== payslip.currency ||
    (context.actor.role !== "owner" && advance.branchId !== payslip.branchId)
  )
    invalid("Choose a salary advance for this employee and payslip currency.");
  await repay(
    context,
    advance,
    {
      method: "payroll",
      payslipId: payslip.id,
      revision: body.advanceRevision,
      amountMinor: body.amountMinor,
    },
    revision,
  );
}

export async function adminSalaryAdvances(
  request: Request,
  url: URL,
  db: D1Database,
  actor: AttendanceActor,
  readOnly: boolean,
) {
  if (actor.role !== "owner")
    throw new PosError(
      403,
      "FORBIDDEN",
      "Business owner access is required for salary advances.",
    );
  const { method } = request;
  if (method !== "GET" && readOnly)
    throw new PosError(
      402,
      "SUBSCRIPTION_EXPIRED",
      "Salary advances are read-only.",
    );
  const context = { db, actor, now: new Date().toISOString() };
  const suffix = url.pathname.slice(salaryAdvanceEndpoint.length);
  if (!suffix && method === "GET") return listAdvances(context, url);
  if (!suffix && method === "POST")
    return saveAdvance(context, await bodyOf(request));
  if (suffix === "/options" && method === "GET") return options(context);
  const route = suffix.match(
    /^\/([a-zA-Z0-9_-]{1,80})(?:\/(repayments)(?:\/([a-zA-Z0-9_-]{1,80}))?)?$/,
  );
  if (!route) missing("Salary advance resource");
  const advance = await readAdvance(context, route[1]);
  if (!route[2] && method === "GET") return advanceDetail(context, advance);
  if (!route[2] && method === "PATCH")
    return saveAdvance(context, await bodyOf(request), advance);
  if (!route[2] && method === "DELETE") {
    const revision = integer(
      (await bodyOf(request)).revision,
      "advance revision",
      0,
    );
    const deleted = await sql(
      db,
      `DELETE FROM employee_salary_advance AS a WHERE a.business_id=? AND a.id=? AND a.revision=?
      AND NOT EXISTS (SELECT 1 FROM employee_salary_advance_repayment r WHERE r.business_id=a.business_id AND r.advance_id=a.id)`,
      actor.businessId,
      advance.id,
      revision,
    ).run();
    if (!deleted.meta.changes)
      conflict("Only an unchanged advance without repayments can be deleted.");
    return respond({ deleted: true });
  }
  if (route[2] && !route[3] && method === "POST") {
    await repay(context, advance, await bodyOf(request));
    return advanceDetail(context, await readAdvance(context, advance.id));
  }
  if (route[3] && method === "DELETE") {
    const payment = (await readRepayments(context, advance)).results.find(
      ({ id }) => id === route[3],
    );
    if (!payment) missing("Advance repayment");
    if (payment.status !== "scheduled" || !payment.runId)
      conflict("Only a scheduled payroll deduction can be removed.");
    const { revision } = await bodyOf(request);
    await applyRepayment(context, advance, revision, [
      payrollWriteGuard(context, payment.runId, payment.runRevision),
      sql(
        db,
        "DELETE FROM payroll_payslip_line WHERE business_id=? AND id=?",
        actor.businessId,
        payment.payslipLineId,
      ),
      payrollHistoryEntry(
        context,
        payment.runId,
        "advance-repayment",
        null,
        (await payrollSnapshot(context, payment.runId)) ?? "[]",
      ),
    ]);
    return advanceDetail(context, await readAdvance(context, advance.id));
  }
  return respond({ error: "Method not allowed" }, 405);
}
