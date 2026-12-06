import { bookingMoneyFactor, hasPrecision } from "../../../shared/bookingQuote";
import type {
  EmployeeSalary,
  EmployeeSalaryChange,
} from "../../../shared/employeeSalary";
import type { AttendanceActor } from "./attendanceAccess";
import {
  bodyOf,
  conflict,
  currencyOf,
  integer,
  invalid,
  missing,
  optionalText,
  PosError,
  respond,
  sql,
} from "./posApiCore";

const salaryLog = "$.basicSalaryChanges";

export async function manageEmployeeSalary(
  request: Request,
  db: D1Database,
  actor: AttendanceActor,
  employeeId: string,
  readOnly: boolean,
) {
  if (actor.role !== "owner")
    throw new PosError(
      403,
      "FORBIDDEN",
      "Business owner access is required to manage basic salary.",
    );
  if (request.method !== "GET" && request.method !== "PATCH")
    return respond({ error: "Method not allowed" }, 405);
  if (request.method === "PATCH" && readOnly)
    throw new PosError(
      402,
      "SUBSCRIPTION_EXPIRED",
      "The subscription allows salary history reads only.",
    );

  const row = await sql(
    db,
    `SELECT e.basic_salary AS amountMinor,coalesce(e.basic_salary_currency,b.currency) AS currency,
      json_extract(e.employee_log_json,'${salaryLog}') AS changesJson,u.display_name AS changedByName
    FROM employee e JOIN businesses b ON b.id=e.business_id
    JOIN memberships m ON m.business_id=e.business_id AND m.user_id=? AND m.role='owner'
    JOIN users u ON u.id=m.user_id WHERE e.business_id=? AND e.id=?`,
    actor.userId,
    actor.businessId,
    employeeId,
  ).first<{
    amountMinor: number | null;
    currency: string;
    changesJson: string;
    changedByName: string;
  }>();
  if (!row) missing("Employee");

  const changes = (
    JSON.parse(row.changesJson) as EmployeeSalaryChange[]
  ).reverse();
  const salary: EmployeeSalary = {
    amountMinor: row.amountMinor,
    currency: currencyOf(row.currency),
    revision: changes.length,
    changes,
  };
  if (request.method === "GET") return respond(salary);

  const body = await bodyOf(request);
  if (
    integer(body.revision, "salary revision", 0) !== salary.revision ||
    body.currency !== salary.currency
  )
    conflict("Basic salary or currency changed. Reload before saving.");
  const factor = bookingMoneyFactor(salary.currency);
  const amount = body.basicSalary;
  if (typeof amount !== "number" || amount < 0 || !hasPrecision(amount, factor))
    invalid("Invalid basic salary.");
  const amountMinor = integer(Math.round(amount * factor), "basic salary", 0);
  if (amountMinor === salary.amountMinor)
    invalid("Enter a different basic salary.");

  const change: EmployeeSalaryChange = {
    previousAmountMinor: salary.amountMinor,
    amountMinor,
    currency: salary.currency,
    changedAt: new Date().toISOString(),
    changedByUserId: actor.userId,
    changedByName: row.changedByName,
    note: optionalText(body.note, "salary change note", 500),
  };
  const saved = await sql(
    db,
    `UPDATE employee SET basic_salary=?,basic_salary_currency=?,
      employee_log_json=json_insert(employee_log_json,'${salaryLog}[#]',json(?)),updated_at=CURRENT_TIMESTAMP
    WHERE business_id=? AND id=? AND json_array_length(employee_log_json,'${salaryLog}')=?
      AND coalesce(basic_salary_currency,(SELECT currency FROM businesses WHERE id=employee.business_id))=?
      AND EXISTS (SELECT 1 FROM memberships WHERE business_id=employee.business_id AND user_id=? AND role='owner')`,
    amountMinor,
    salary.currency,
    JSON.stringify(change),
    actor.businessId,
    employeeId,
    salary.revision,
    salary.currency,
    actor.userId,
  ).run();
  if (!saved.meta.changes)
    conflict("Basic salary or access changed. Reload before saving.");
  return respond({
    ...salary,
    amountMinor,
    revision: salary.revision + 1,
    changes: [change, ...changes],
  });
}
