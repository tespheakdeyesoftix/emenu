import { bookingDateAt } from "../../../shared/booking";
import { bookingMoneyFactor, hasPrecision } from "../../../shared/bookingQuote";
import {
  employeeGenders,
  employeeListSorts,
  employeeStatuses,
  type EmployeeBranch,
  type EmployeeEmergencyContact,
  type EmployeeListRow,
  type EmployeeProfile,
  type EmployeeReference,
  type EmployeeSettingCategory,
  type EmployeeSettings,
} from "../../../shared/employees";
import { readEmployeeSettings } from "./employeeSettings";
import {
  boolean,
  bodyOf,
  choice,
  conflict,
  currencyOf,
  integer,
  invalid,
  list,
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

export type EmployeeActor = { businessId: string; userId: string };

type DirectoryRow = Omit<
  EmployeeListRow,
  "branchIds" | "hasPhoto" | "allowPosAssignment" | "canEdit"
> & {
  branchIdsJson: string;
  hasPhoto: number;
  allowPosAssignment: number;
};

const directoryColumns = `e.id,e.employee_code AS employeeCode,e.employee_name AS employeeName,
  (SELECT json_group_array(a.branch_id ORDER BY a.branch_id) FROM employee_branches a WHERE a.business_id=e.business_id AND a.employee_id=e.id) AS branchIdsJson,
  (SELECT a.branch_id FROM employee_branches a WHERE a.business_id=e.business_id AND a.employee_id=e.id AND a.branch_id=e.primary_branch_id) AS primaryBranchId,
  e.department_id AS departmentId,e.position_id AS positionId,e.employment_type_id AS employmentTypeId,e.status,e.join_date AS joinDate,
  e.allow_pos_assignment AS allowPosAssignment`;

const recordColumns = {
  employeeCode: "employee_code",
  employeeName: "employee_name",
  dateOfBirth: "date_of_birth",
  gender: "gender",
  phoneNumber1: "phone_number_1",
  phoneNumber2: "phone_number_2",
  emailAddress: "email_address",
  address: "address",
  departmentId: "department_id",
  positionId: "position_id",
  employmentTypeId: "employment_type_id",
  reportsToEmployeeId: "reports_to_employee_id",
  joinDate: "join_date",
  status: "status",
  allowPosAssignment: "allow_pos_assignment",
  allowPayrollGeneration: "allow_payroll_generation",
  separationDate: "separation_date",
  separationReasonId: "separation_reason_id",
  separationNote: "separation_note",
  emergencyContacts: "emergency_contacts_json",
  note: "note",
} as const;

type RecordKey = keyof typeof recordColumns;
const recordKeys = Object.keys(recordColumns) as RecordKey[];
type RecordValues = Record<
  Exclude<RecordKey, "allowPosAssignment" | "allowPayrollGeneration">,
  string | null
> & {
  allowPosAssignment: 0 | 1;
  allowPayrollGeneration: 0 | 1;
};
export type StoredEmployee = RecordValues & {
  id: string;
  photoId: string | null;
  primaryBranchId: string | null;
  branchIdsJson: string;
  revision: string;
  createdAt: string;
  updatedAt: string;
};

function directoryRow(
  { branchIdsJson, hasPhoto, allowPosAssignment, ...row }: DirectoryRow,
  canEdit: boolean,
): EmployeeListRow {
  return {
    ...row,
    hasPhoto: Boolean(hasPhoto),
    allowPosAssignment: Boolean(allowPosAssignment),
    canEdit,
    branchIds: JSON.parse(branchIdsJson),
  };
}

export async function employeeBranches(db: D1Database, businessId: string) {
  const { results } = await sql(
    db,
    `SELECT id,name,is_active AS isActive FROM branches
    WHERE business_id=? ORDER BY is_default DESC,name COLLATE NOCASE,id`,
    businessId,
  ).all<EmployeeBranch>();
  return results;
}

export async function readEmployee(
  db: D1Database,
  businessId: string,
  id: string,
) {
  const select = recordKeys.filter(
    (key) =>
      ![
        "employeeCode",
        "employeeName",
        "departmentId",
        "positionId",
        "employmentTypeId",
        "status",
        "allowPosAssignment",
        "joinDate",
      ].includes(key),
  );
  const employee = await sql(
    db,
    `SELECT ${directoryColumns},${select.map((key) => `e.${recordColumns[key]} AS ${key}`).join(",")},
    e.photo_id AS photoId,e.revision,e.created_at AS createdAt,e.updated_at AS updatedAt
    FROM employee e WHERE e.business_id=? AND e.id=?`,
    businessId,
    id,
  ).first<StoredEmployee>();
  if (!employee) missing("Employee");
  return employee;
}

// Run this predicate on the underlying database so the full assignment set participates in authorization.
const employeeWriteAccess = (employeeId = "?") => `EXISTS (
  SELECT 1 FROM memberships m WHERE m.business_id=? AND m.user_id=? AND (
    m.role='owner' OR (m.role='manager' AND (m.branch_access_restricted=0 OR NOT EXISTS (
      SELECT 1 FROM (
        SELECT branch_id FROM employee_branches WHERE business_id=m.business_id AND employee_id=${employeeId}
        UNION ALL SELECT value FROM json_each(?)
      ) AS assigned WHERE NOT EXISTS (
        SELECT 1 FROM user_branch_grants g WHERE g.business_id=m.business_id AND g.user_id=m.user_id AND g.branch_id=assigned.branch_id
      )
    )))
  )
)`;

const accessBindings = (
  actor: EmployeeActor,
  id: string,
  branches: string[] = [],
) => [actor.businessId, actor.userId, id, JSON.stringify(branches)];

export async function canEditEmployee(
  db: D1Database,
  actor: EmployeeActor,
  id: string,
) {
  return Boolean(
    await sql(
      db,
      `SELECT ${employeeWriteAccess()} AS allowed`,
      ...accessBindings(actor, id),
    ).first<number>("allowed"),
  );
}

export function employeeEditRequired(): never {
  throw new PosError(
    403,
    "EMPLOYEE_EDIT_FORBIDDEN",
    "Editing this employee requires access to all assigned branches.",
  );
}

const referenceColumns = "id,employee_name AS name,employee_code AS code";

export async function employeeProfile(
  db: D1Database,
  rawDb: D1Database,
  actor: EmployeeActor,
  employee: StoredEmployee,
): Promise<EmployeeProfile> {
  const {
    reportsToEmployeeId,
    emergencyContacts,
    photoId,
    branchIdsJson,
    ...fields
  } = employee;
  const [canEdit, reportsTo] = await Promise.all([
    canEditEmployee(rawDb, actor, employee.id),
    reportsToEmployeeId
      ? sql(
          db,
          `SELECT ${referenceColumns} FROM employee WHERE business_id=? AND id=?`,
          actor.businessId,
          reportsToEmployeeId,
        ).first<EmployeeReference>()
      : null,
  ]);
  return {
    ...fields,
    employeeCode: fields.employeeCode!,
    employeeName: fields.employeeName!,
    status: fields.status as EmployeeListRow["status"],
    allowPosAssignment: Boolean(fields.allowPosAssignment),
    allowPayrollGeneration: Boolean(fields.allowPayrollGeneration),
    branchIds: JSON.parse(branchIdsJson),
    canEdit,
    reportsTo,
    hasPhoto: Boolean(photoId),
    emergencyContacts: JSON.parse(emergencyContacts ?? "[]"),
  };
}

const searchTerm = (url: URL) =>
  (url.searchParams.get("q") ?? "").trim().slice(0, 120);

export async function employeeReferences(
  db: D1Database,
  actor: EmployeeActor,
  url: URL,
) {
  const query = searchTerm(url);
  const { results } = await sql(
    db,
    `SELECT ${referenceColumns} FROM employee WHERE business_id=?
    AND (instr(lower(employee_name),lower(?))>0 OR instr(lower(employee_code),lower(?))>0)
    ORDER BY employee_name COLLATE NOCASE,id LIMIT 25`,
    actor.businessId,
    query,
    query,
  ).all<EmployeeReference>();
  return respond({ employees: results });
}

async function branchFilter(db: D1Database, businessId: string, url: URL) {
  const parameter = url.searchParams.get("branchId");
  if (!parameter) return null;
  const id = recordId(parameter, "branch");
  if (
    !(await sql(
      db,
      "SELECT id FROM branches WHERE business_id=? AND id=?",
      businessId,
      id,
    ).first())
  )
    missing("Branch");
  return id;
}

export async function employeeDirectory(
  db: D1Database,
  rawDb: D1Database,
  actor: EmployeeActor,
  url: URL,
  readOnly: boolean,
) {
  const branch = await branchFilter(db, actor.businessId, url);
  const query = searchTerm(url);
  const { limit, offset, page } = pagination(url);
  const sort = choice(
    url.searchParams.get("sort") || "nameAZ",
    "sort order",
    employeeListSorts,
  );
  const orderBy = {
    nameAZ: "e.employee_name COLLATE NOCASE",
    nameZA: "e.employee_name COLLATE NOCASE DESC",
    codeAZ: "e.employee_code COLLATE NOCASE",
    joinNewest: "e.join_date DESC NULLS LAST,e.employee_name COLLATE NOCASE",
    joinOldest: "e.join_date ASC NULLS LAST,e.employee_name COLLATE NOCASE",
  }[sort];
  const filters = [
    "e.business_id=?",
    "(instr(lower(e.employee_name),lower(?))>0 OR instr(lower(e.employee_code),lower(?))>0)",
  ];
  const params: unknown[] = [actor.businessId, query, query];
  if (branch) {
    filters.push(
      "EXISTS (SELECT 1 FROM employee_branches a WHERE a.business_id=e.business_id AND a.employee_id=e.id AND a.branch_id=?)",
    );
    params.push(branch);
  }
  for (const filter of [
    "status",
    "departmentId",
    "positionId",
    "employmentTypeId",
  ] as const) {
    const value = url.searchParams.get(filter);
    if (!value) continue;
    filters.push(`e.${recordColumns[filter]}=?`);
    params.push(
      filter === "status"
        ? choice(value, "status", employeeStatuses)
        : recordId(value, filter),
    );
  }
  const from = date(url.searchParams.get("joinFrom"), "join date from");
  const to = date(url.searchParams.get("joinTo"), "join date to");
  if (from && to && from > to) invalid("Enter a valid join date range.");
  if (from) {
    filters.push("e.join_date>=?");
    params.push(from);
  }
  if (to) {
    filters.push("e.join_date<=?");
    params.push(to);
  }
  const where = `FROM employee e WHERE ${filters.join(" AND ")}`;
  const [rows, count] = await db.batch([
    sql(
      db,
      `SELECT ${directoryColumns},(e.photo_id IS NOT NULL) AS hasPhoto ${where} ORDER BY ${orderBy},e.id LIMIT ? OFFSET ?`,
      ...params,
      limit,
      offset,
    ),
    sql(db, `SELECT COUNT(*) AS total ${where}`, ...params),
  ]);
  const entries = rows.results as DirectoryRow[];
  const editableIds = new Set<string>();
  if (!readOnly && entries.length) {
    const { results } = await sql(
      rawDb,
      `SELECT entry.value AS id FROM json_each(?) entry WHERE ${employeeWriteAccess("entry.value")}`,
      JSON.stringify(entries.map((row) => row.id)),
      actor.businessId,
      actor.userId,
      "[]",
    ).all<{ id: string }>();
    for (const { id } of results) editableIds.add(id);
  }
  const total = (count.results[0] as { total: number } | undefined)?.total ?? 0;
  return respond({
    employees: entries.map((row) => directoryRow(row, editableIds.has(row.id))),
    page,
    total,
    hasMore: offset + limit < total,
  });
}

export async function employeeOverview(
  db: D1Database,
  actor: EmployeeActor,
  url: URL,
) {
  const branch = await branchFilter(db, actor.businessId, url);
  const selection = `WITH selected AS (SELECT e.id,e.business_id,e.status,e.department_id FROM employee e WHERE e.business_id=?
    AND (? IS NULL OR EXISTS (SELECT 1 FROM employee_branches a WHERE a.business_id=e.business_id AND a.employee_id=e.id AND a.branch_id=?)))`;
  const bindings = [actor.businessId, branch, branch];
  const [counts, byBranch, byDepartment] = await db.batch<{
    id: string | null;
    count: number;
  }>([
    sql(
      db,
      `${selection} SELECT status AS id,COUNT(*) AS count FROM selected GROUP BY status`,
      ...bindings,
    ),
    sql(
      db,
      `${selection} SELECT a.branch_id AS id,COUNT(*) AS count FROM selected e
      JOIN employee_branches a ON a.business_id=e.business_id AND a.employee_id=e.id
      WHERE (? IS NULL OR a.branch_id=?) GROUP BY a.branch_id`,
      ...bindings,
      branch,
      branch,
    ),
    sql(
      db,
      `${selection} SELECT department_id AS id,COUNT(*) AS count FROM selected GROUP BY department_id`,
      ...bindings,
    ),
  ]);
  const totals = { total: 0, active: 0, inactive: 0, separated: 0 };
  for (const { id, count } of counts.results) {
    totals[id as keyof typeof totals] = count;
    totals.total += count;
  }
  return respond({
    counts: totals,
    byBranch: byBranch.results,
    byDepartment: byDepartment.results,
  });
}

function email(value: unknown) {
  const address = optionalText(value, "email", 254);
  if (address && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(address))
    invalid("Enter a valid email address.");
  return address;
}

function date(value: unknown, label: string) {
  const text = optionalText(value, label, 10);
  if (text === null) return null;
  const parsed = new Date(`${text}T00:00:00.000Z`);
  if (
    !/^\d{4}-\d{2}-\d{2}$/.test(text) ||
    !Number.isFinite(+parsed) ||
    parsed.toISOString().slice(0, 10) !== text
  )
    invalid(`Invalid ${label}`);
  return text;
}

function optionalId(value: unknown, field: string) {
  return value == null || value === "" ? null : recordId(value, field);
}

function emergencyContacts(value: unknown): EmployeeEmergencyContact[] {
  return list(value ?? [], "emergency contacts", 20).map((value) => {
    const contact = object(value);
    return {
      name: string(contact.name, "emergency contact name"),
      phone: string(contact.phone, "emergency contact phone", 48),
      relationship: optionalText(contact.relationship, "relationship", 80),
      alternatePhone: optionalText(
        contact.alternatePhone,
        "alternate phone",
        48,
      ),
      email: email(contact.email),
      note: optionalText(contact.note, "emergency contact note", 500),
    };
  });
}

function employeeValues(
  body: Record<string, unknown>,
  prior: StoredEmployee | null,
  settings: EmployeeSettings,
): RecordValues {
  const value = (key: RecordKey) =>
    Object.hasOwn(body, key) ? body[key] : prior?.[key];
  const option = (key: RecordKey, category: EmployeeSettingCategory) => {
    const id = optionalId(value(key), key);
    if (
      id &&
      id !== prior?.[key] &&
      !settings[category].some((option) => option.id === id && option.isActive)
    )
      invalid(`Choose an active ${key} from this business.`);
    return id;
  };
  const status = choice(
    value("status") ?? "active",
    "status",
    employeeStatuses,
  );
  const joinDate = date(value("joinDate"), "join date");
  const gender = optionalText(value("gender"), "gender", 80);
  const allowPosAssignment = Object.hasOwn(body, "allowPosAssignment")
    ? boolean(body.allowPosAssignment, "allow POS assignment")
    : prior?.allowPosAssignment === 1;
  const allowPayrollGeneration = Object.hasOwn(body, "allowPayrollGeneration")
    ? boolean(body.allowPayrollGeneration, "allow payroll generation")
    : (prior?.allowPayrollGeneration ?? 1) === 1;
  const separationDate =
    status === "separated"
      ? date(value("separationDate"), "separation date")
      : null;
  if (
    status === "separated" &&
    (!separationDate || (joinDate && separationDate < joinDate))
  )
    invalid("Enter a separation date on or after the join date.");
  return {
    employeeCode: string(value("employeeCode"), "employee code", 80),
    employeeName: string(value("employeeName"), "employee name", 160),
    dateOfBirth: date(value("dateOfBirth"), "date of birth"),
    gender:
      gender && gender !== prior?.gender
        ? choice(gender.toLowerCase(), "gender", employeeGenders)
        : gender,
    phoneNumber1: optionalText(value("phoneNumber1"), "primary phone", 48),
    phoneNumber2: optionalText(value("phoneNumber2"), "alternate phone", 48),
    emailAddress: email(value("emailAddress")),
    address: optionalText(value("address"), "address", 1000),
    departmentId: option("departmentId", "departments"),
    positionId: option("positionId", "positions"),
    employmentTypeId: option("employmentTypeId", "employmentTypes"),
    reportsToEmployeeId: optionalId(
      value("reportsToEmployeeId"),
      "reporting manager",
    ),
    joinDate,
    status,
    allowPosAssignment: allowPosAssignment ? 1 : 0,
    allowPayrollGeneration: allowPayrollGeneration ? 1 : 0,
    separationDate,
    separationReasonId:
      status === "separated"
        ? option("separationReasonId", "separationReasons")
        : null,
    separationNote:
      status === "separated"
        ? optionalText(value("separationNote"), "separation note", 2000)
        : null,
    emergencyContacts: Object.hasOwn(body, "emergencyContacts")
      ? JSON.stringify(emergencyContacts(body.emergencyContacts))
      : (prior?.emergencyContacts ?? "[]"),
    note: optionalText(value("note"), "note", 2000),
  };
}

function resolveAssignments(
  body: Record<string, unknown>,
  prior: StoredEmployee | null,
  branches: EmployeeBranch[],
) {
  const existing: string[] = prior ? JSON.parse(prior.branchIdsJson) : [];
  const active = branches.filter((branch) => branch.isActive);
  const next =
    body.branchIds !== undefined
      ? list(body.branchIds, "assigned branches", 500).map((id) =>
          recordId(id, "branch"),
        )
      : prior
        ? existing
        : active.length === 1
          ? [active[0].id]
          : [];
  if (
    !next.length ||
    new Set(next).size !== next.length ||
    next.some(
      (id) =>
        !existing.includes(id) && !active.some((branch) => branch.id === id),
    )
  )
    invalid("Choose eligible branches for this employee.");
  const primary =
    next.length === 1 && !body.primaryBranchId
      ? next[0]
      : optionalId(
          body.primaryBranchId ?? prior?.primaryBranchId,
          "primary branch",
        );
  if (!primary || !next.includes(primary))
    invalid("Choose a primary branch from the assigned branches.");
  return { next, primary, added: next.filter((id) => !existing.includes(id)) };
}

const noReportingCycle = `NOT EXISTS (
  WITH RECURSIVE reporting_chain(id) AS (
    SELECT ? UNION SELECT e.reports_to_employee_id FROM employee e JOIN reporting_chain r ON e.id=r.id
    WHERE e.business_id=? AND e.reports_to_employee_id IS NOT NULL
  ) SELECT 1 FROM reporting_chain WHERE id=?
)`;

export async function saveEmployee(
  request: Request,
  db: D1Database,
  rawDb: D1Database,
  actor: EmployeeActor & { timezone: string },
  prior: StoredEmployee | null,
) {
  const body = await bodyOf(request);
  const id = prior?.id ?? newId("emp");
  if (
    Object.keys(body).some(
      (key) =>
        !Object.hasOwn(recordColumns, key) &&
        !["branchIds", "primaryBranchId", "revision"].includes(key) &&
        !(
          prior === null && ["basicSalary", "basicSalaryCurrency"].includes(key)
        ),
    )
  )
    invalid("The employee record contains unsupported fields.");
  if (prior && !(await canEditEmployee(rawDb, actor, id)))
    employeeEditRequired();
  if (prior && body.revision !== prior.revision)
    conflict("This employee has changed. Reload and try again.");
  const hasSalary = !prior && body.basicSalary != null;
  const [{ settings, encoded }, branches, businessCurrency] = await Promise.all(
    [
      readEmployeeSettings(db, actor.businessId),
      employeeBranches(db, actor.businessId),
      hasSalary
        ? sql(
            rawDb,
            "SELECT currency FROM businesses WHERE id=?",
            actor.businessId,
          ).first<string>("currency")
        : null,
    ],
  );
  const salaryCurrency = hasSalary ? currencyOf(businessCurrency) : null;
  let basicSalary: number | null = null;
  if (salaryCurrency) {
    if (
      body.basicSalaryCurrency != null &&
      body.basicSalaryCurrency !== salaryCurrency
    )
      conflict(
        "The business currency changed. Reload before entering basic salary.",
      );
    const factor = bookingMoneyFactor(salaryCurrency);
    const amount = body.basicSalary;
    if (
      typeof amount !== "number" ||
      amount < 0 ||
      !hasPrecision(amount, factor)
    )
      invalid("Invalid basic salary.");
    basicSalary = integer(Math.round(amount * factor), "basic salary", 0);
  }
  const { next, primary, added } = resolveAssignments(body, prior, branches);
  const values = employeeValues(body, prior, settings);
  const reportsTo = values.reportsToEmployeeId;
  if (reportsTo === id) invalid("An employee cannot report to themselves.");
  if (
    reportsTo &&
    Object.hasOwn(body, "reportsToEmployeeId") &&
    !(await sql(
      db,
      "SELECT id FROM employee WHERE business_id=? AND id=?",
      actor.businessId,
      reportsTo,
    ).first())
  )
    invalid("Choose a reporting manager you can access in this business.");
  if (
    reportsTo &&
    !(await sql(
      rawDb,
      `SELECT ${noReportingCycle} AS valid`,
      reportsTo,
      actor.businessId,
      id,
    ).first<number>("valid"))
  )
    invalid("This reporting manager would create a reporting cycle.");

  const revision = newId("rev");
  const guard = `${employeeWriteAccess()}
    AND EXISTS (SELECT 1 FROM businesses WHERE id=? AND employee_settings_json=? AND (? IS NULL OR currency=?))
    AND NOT EXISTS (SELECT 1 FROM json_each(?) AS requested WHERE NOT EXISTS (
      SELECT 1 FROM branches WHERE business_id=? AND id=requested.value AND is_active=1
    )) AND ${noReportingCycle}`;
  const checks = [
    ...accessBindings(actor, id, next),
    actor.businessId,
    encoded,
    salaryCurrency,
    salaryCurrency,
    JSON.stringify(added),
    actor.businessId,
    reportsTo,
    actor.businessId,
    id,
  ];
  const bindings = recordKeys.map((key) => values[key]);
  const insertColumns = [
    "id",
    "business_id",
    "primary_branch_id",
    "revision",
    ...Object.values(recordColumns),
  ];
  const insertBindings: (string | number | null)[] = [
    id,
    actor.businessId,
    primary,
    revision,
    ...bindings,
  ];
  if (salaryCurrency) {
    insertColumns.push("basic_salary", "basic_salary_currency");
    insertBindings.push(basicSalary, salaryCurrency);
  }
  const save = prior
    ? sql(
        rawDb,
        `UPDATE employee SET primary_branch_id=?,revision=?,${recordKeys.map((key) => `${recordColumns[key]}=?`).join(",")},updated_at=CURRENT_TIMESTAMP
        WHERE business_id=? AND id=? AND revision=? AND ${guard}`,
        primary,
        revision,
        ...bindings,
        actor.businessId,
        id,
        prior.revision,
        ...checks,
      )
    : sql(
        rawDb,
        `INSERT INTO employee (${insertColumns.join(",")})
        SELECT ${insertBindings.map(() => "?").join(",")} WHERE ${guard}`,
        ...insertBindings,
        ...checks,
      );
  const changed = `EXISTS (SELECT 1 FROM employee WHERE business_id=? AND id=? AND revision=?)`;
  const version = [actor.businessId, id, revision];
  const selected = JSON.stringify(next);
  const retiring =
    prior &&
    (JSON.parse(prior.branchIdsJson) as string[]).some(
      (branch) => !next.includes(branch),
    );
  const availabilityChanged =
    retiring || (prior && prior.status !== values.status);
  try {
    const [saved] = await rawDb.batch([
      save,
      sql(
        rawDb,
        `INSERT INTO employee_branches (business_id,employee_id,branch_id) SELECT ?,?,value FROM json_each(?) WHERE ${changed}
        ON CONFLICT(business_id,employee_id,branch_id) DO NOTHING`,
        actor.businessId,
        id,
        selected,
        ...version,
      ),
      sql(
        rawDb,
        `DELETE FROM employee_branches WHERE business_id=? AND employee_id=? AND branch_id NOT IN (SELECT value FROM json_each(?)) AND ${changed}`,
        actor.businessId,
        id,
        selected,
        ...version,
      ),
      ...(retiring
        ? [
            sql(
              rawDb,
              `UPDATE employee_shift_assignment SET retired_on=?,revision=?,updated_by_user_id=?,updated_at=CURRENT_TIMESTAMP
        WHERE business_id=? AND employee_id=? AND retired_on IS NULL AND branch_id NOT IN (SELECT value FROM json_each(?)) AND ${changed}`,
              bookingDateAt(Date.now(), actor.timezone),
              newId("rev"),
              actor.userId,
              actor.businessId,
              id,
              selected,
              ...version,
            ),
          ]
        : []),
      ...(availabilityChanged
        ? [
            sql(
              rawDb,
              `UPDATE businesses SET attendance_revision=attendance_revision+1 WHERE id=? AND ${changed}`,
              actor.businessId,
              ...version,
            ),
          ]
        : []),
    ]);
    if (!saved.meta.changes) {
      if (
        !(await sql(
          rawDb,
          `SELECT ${employeeWriteAccess()} AS allowed`,
          ...accessBindings(actor, id, next),
        ).first<number>("allowed"))
      )
        employeeEditRequired();
      conflict(
        "Employee details, settings, or branch assignments changed. Reload and try again.",
      );
    }
  } catch (error) {
    const message = String(error);
    if (
      salaryCurrency &&
      message.includes(
        "table employee has no column named basic_salary_currency",
      )
    )
      throw new PosError(
        503,
        "EMPLOYEE_SALARY_UNAVAILABLE",
        "Saving basic salary requires a database update. Clear the Basic Salary field to save the employee now.",
      );
    if (
      message.includes(
        "UNIQUE constraint failed: employee.business_id, employee.employee_code",
      )
    )
      conflict("An employee already uses this code.", "EMPLOYEE_CODE_EXISTS");
    throw error;
  }
  return respond({ id, revision }, prior ? 200 : 201);
}

export async function updateEmployeePhoto(
  db: D1Database,
  actor: EmployeeActor,
  employee: StoredEmployee,
  photoId: string | null,
) {
  const revision = newId("rev");
  const result = await sql(
    db,
    `UPDATE employee SET photo_id=?,revision=?,updated_at=CURRENT_TIMESTAMP
    WHERE business_id=? AND id=? AND revision=? AND ${employeeWriteAccess()}`,
    photoId,
    revision,
    actor.businessId,
    employee.id,
    employee.revision,
    ...accessBindings(actor, employee.id),
  ).run();
  if (!result.meta.changes)
    conflict("This employee or your access has changed. Reload and try again.");
  return revision;
}

export async function deleteEmployee(
  db: D1Database,
  actor: EmployeeActor,
  employee: StoredEmployee,
  expectedRevision: string,
) {
  if (!(await canEditEmployee(db, actor, employee.id))) employeeEditRequired();
  if (expectedRevision !== employee.revision)
    conflict("This employee has changed. Reload and try again.");
  const reports =
    "SELECT 1 FROM employee WHERE business_id=? AND reports_to_employee_id=?";
  const commissions =
    "SELECT 1 FROM sale_product_commission WHERE business_id=? AND employee_id=?";
  const payroll =
    "SELECT 1 FROM payroll_payslip WHERE business_id=? AND employee_id=? UNION ALL SELECT 1 FROM employee_salary_advance WHERE business_id=? AND employee_id=?";
  const history = `SELECT 1 FROM attendance WHERE business_id=?1 AND employee_id=?2
    UNION ALL SELECT 1 FROM leave_request WHERE business_id=?1 AND employee_id=?2 LIMIT 1`;
  if (await sql(db, history, actor.businessId, employee.id).first())
    conflict(
      "Employees with attendance or leave history can be marked inactive or separated.",
      "EMPLOYEE_HAS_ATTENDANCE",
    );
  const removed = await sql(
    db,
    `DELETE FROM employee WHERE business_id=? AND id=? AND revision=?
      AND ${employeeWriteAccess()} AND NOT EXISTS (${reports}) AND NOT EXISTS (${commissions}) AND NOT EXISTS (${payroll})`,
    actor.businessId,
    employee.id,
    expectedRevision,
    ...accessBindings(actor, employee.id),
    actor.businessId,
    employee.id,
    actor.businessId,
    employee.id,
    actor.businessId,
    employee.id,
    actor.businessId,
    employee.id,
  ).run();
  if (removed.meta.changes) return;
  if (!(await canEditEmployee(db, actor, employee.id))) employeeEditRequired();
  if (await sql(db, commissions, actor.businessId, employee.id).first())
    conflict(
      "Employees with recorded commissions can be marked inactive or separated.",
      "EMPLOYEE_HAS_COMMISSIONS",
    );
  if (
    await sql(
      db,
      payroll,
      actor.businessId,
      employee.id,
      actor.businessId,
      employee.id,
    ).first()
  )
    conflict(
      "Employees with payroll history can be marked inactive or separated.",
      "EMPLOYEE_HAS_PAYROLL",
    );
  if (await sql(db, reports, actor.businessId, employee.id).first())
    conflict(
      "Reassign employees who report to this employee before deleting.",
      "EMPLOYEE_HAS_REPORTS",
    );
  conflict("This employee has changed. Reload and try again.");
}
