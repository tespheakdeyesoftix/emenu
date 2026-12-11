import {
  isPayrollComponentAlwaysVisible,
  payrollComponents,
  type PayrollComponent,
  type SalaryComponentSettings,
} from "../../../shared/employeePayroll";
import { salaryAdvanceComponentCode } from "../../../shared/employeeSalaryAdvance";
import type { AttendanceActor } from "./attendanceAccess";
import {
  boolean,
  bodyOf,
  choice,
  conflict,
  integer,
  invalid,
  list,
  object,
  PosError,
  recordId,
  respond,
  sql,
  string,
} from "./posApiCore";

const defaults: PayrollComponent[] = Object.entries(payrollComponents).map(
  ([code, component], index) => ({
    code,
    ...component,
    position: index + 1,
    visible: code !== salaryAdvanceComponentCode,
    directionEditable: false,
  }),
);
type StoredComponent = Omit<
  PayrollComponent,
  "visible" | "directionEditable"
> & { visible: number; used?: number };

export function seedPayrollComponents(db: D1Database, businessId: string) {
  return sql(
    db,
    `INSERT INTO payroll_component(business_id,code,label,direction,sort_position,is_visible)
    SELECT ?,value->>'code',value->>'label',value->>'direction',value->>'position',value->>'visible' FROM json_each(?) WHERE 1
    ON CONFLICT(business_id,code) DO NOTHING`,
    businessId,
    JSON.stringify(defaults),
  );
}

function componentQuery(
  db: D1Database,
  businessId: string,
  includeUsage = false,
) {
  return sql(
    db,
    `SELECT c.code,c.label,c.direction,c.sort_position AS position,c.is_visible AS visible
    ${includeUsage ? ",EXISTS (SELECT 1 FROM payroll_payslip_line l WHERE l.business_id=c.business_id AND l.component_code=c.code) AS used" : ""}
    FROM payroll_component c WHERE c.business_id=?`,
    businessId,
  );
}

function mergeComponents(rows: StoredComponent[]) {
  const components = new Map(
    defaults.map((component) => [component.code, component]),
  );
  for (const { used, ...component } of rows) {
    components.set(component.code, {
      ...component,
      visible:
        isPayrollComponentAlwaysVisible(component.code) ||
        Boolean(component.visible),
      directionEditable:
        used === 0 && !Object.hasOwn(payrollComponents, component.code),
    });
  }
  return [...components.values()].sort(
    (a, b) => a.position - b.position || (a.code < b.code ? -1 : 1),
  );
}

export async function readPayrollComponents(
  db: D1Database,
  businessId: string,
) {
  return mergeComponents(
    (await componentQuery(db, businessId).all<StoredComponent>()).results,
  );
}

async function readSettings(
  db: D1Database,
  businessId: string,
): Promise<SalaryComponentSettings> {
  const [settings, rows] = await db.batch([
    sql(
      db,
      "SELECT payroll_components_revision AS revision FROM businesses WHERE id=?",
      businessId,
    ),
    componentQuery(db, businessId, true),
  ]);
  const business = settings.results[0] as { revision: number };
  return {
    revision: business.revision,
    components: mergeComponents(rows.results as StoredComponent[]),
  };
}

function orderOnly(
  body: Record<string, unknown>,
  saved: SalaryComponentSettings,
) {
  const order = list(body.order, "component order", saved.components.length);
  const previousOrder = saved.components.map(({ code }) => code);
  if (JSON.stringify(body.expectedOrder) !== JSON.stringify(previousOrder))
    conflict("Salary component order changed. Reload and try again.");
  const known = new Map(
    saved.components.map((component) => [component.code, component]),
  );
  if (order.some((code) => typeof code !== "string" || !known.has(code)))
    invalid("Invalid salary component order.");
  return order.map((code) => known.get(code as string)!);
}

export async function manageSalaryComponents(
  request: Request,
  db: D1Database,
  actor: AttendanceActor,
  readOnly: boolean,
) {
  if (actor.role !== "owner")
    throw new PosError(
      403,
      "FORBIDDEN",
      "Business owner access is required for salary components.",
    );
  if (request.method !== "GET" && request.method !== "PUT")
    return respond({ error: "Method not allowed" }, 405);
  if (request.method === "GET")
    return respond(await readSettings(db, actor.businessId));
  if (readOnly)
    throw new PosError(
      402,
      "SUBSCRIPTION_EXPIRED",
      "Salary component settings are read-only.",
    );

  const body = await bodyOf(request);
  const saved = await readSettings(db, actor.businessId);
  const revision =
    body.components === undefined
      ? saved.revision
      : integer(body.revision, "component settings revision", 0);
  if (revision !== saved.revision)
    conflict("Salary component settings changed. Reload and try again.");
  const input =
    body.components === undefined
      ? orderOnly(body, saved)
      : list(body.components, "salary components", 100);
  const observed = new Set<string>();
  const existing = new Map(
    saved.components.map((component) => [component.code, component]),
  );
  const desired = input.map((value, index) => {
    const item = object(value);
    const code = recordId(item.code, "component code");
    if (observed.has(code))
      invalid("Include each salary component exactly once.");
    observed.add(code);
    const before = existing.get(code);
    if (!before && !/^CUSTOM_[a-f0-9]{32}$/.test(code))
      invalid("Invalid custom salary component code.");
    const direction = choice(item.direction, "component type", [
      "earning",
      "deduction",
    ]);
    if (before && !before.directionEditable && direction !== before.direction)
      conflict(
        "The type is fixed for built-in components and components already used in payroll.",
      );
    const visible = boolean(item.visible, "component visibility");
    const label = string(item.label, "component name", 120);
    if (
      before &&
      isPayrollComponentAlwaysVisible(code) &&
      label !== before.label
    )
      invalid(
        "Basic salary, standard commission, and OT commission names are read-only.",
      );
    if (!visible && isPayrollComponentAlwaysVisible(code))
      invalid(
        "Basic salary, standard commission, and OT commission must be visible.",
      );
    return {
      code,
      direction,
      position: index + 1,
      label,
      visible: Number(visible),
    };
  });
  if (saved.components.some(({ code }) => !observed.has(code)))
    invalid("Include each existing salary component.");
  const encoded = JSON.stringify(desired);
  try {
    await db.batch([
      seedPayrollComponents(db, actor.businessId),
      sql(
        db,
        `UPDATE businesses SET payroll_components_revision=CASE WHEN payroll_components_revision=?2
        AND EXISTS (SELECT 1 FROM memberships WHERE business_id=?1 AND user_id=?3 AND role='owner')
        AND NOT EXISTS (SELECT 1 FROM json_each(?4) j JOIN payroll_component c ON c.business_id=?1 AND c.code=j.value->>'code'
          WHERE c.direction<>j.value->>'direction'
          AND EXISTS (SELECT 1 FROM payroll_payslip_line l WHERE l.business_id=c.business_id AND l.component_code=c.code))
        THEN payroll_components_revision+1 ELSE NULL END WHERE id=?1`,
        actor.businessId,
        revision,
        actor.userId,
        encoded,
      ),
      sql(
        db,
        `INSERT INTO payroll_component(business_id,code,label,direction,sort_position,is_visible)
        SELECT ?,value->>'code',value->>'label',value->>'direction',value->>'position',value->>'visible' FROM json_each(?) WHERE 1
        ON CONFLICT(business_id,code) DO UPDATE SET label=excluded.label,direction=excluded.direction,
        sort_position=excluded.sort_position,is_visible=excluded.is_visible`,
        actor.businessId,
        encoded,
      ),
      sql(
        db,
        `UPDATE payroll_payslip_line AS l SET label=c.label FROM payroll_component c
        WHERE l.business_id=?1 AND c.business_id=l.business_id AND c.code=l.component_code AND c.label<>l.label
        AND EXISTS (SELECT 1 FROM payroll_payslip p JOIN payroll_run r ON r.business_id=p.business_id AND r.id=p.run_id
          WHERE p.business_id=l.business_id AND p.id=l.payslip_id AND r.finalized_at IS NULL)`,
        actor.businessId,
      ),
    ]);
  } catch (error) {
    if (String(error).includes("businesses.payroll_components_revision"))
      conflict(
        "Salary component settings, usage, or access changed. Reload and try again.",
      );
    throw error;
  }
  return respond(await readSettings(db, actor.businessId));
}
