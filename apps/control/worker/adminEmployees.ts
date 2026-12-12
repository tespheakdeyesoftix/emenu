import {
  employeePhotoMaxBytes,
  employeeSettingCategories,
  type EmployeeSettingCategory,
} from "../../../shared/employees";
import { spaCommissionPath } from "../../../shared/spaCommission";
import { salaryComponentPath } from "../../../shared/employeePayroll";
import {
  employeeCommissionDetailsEndpoint,
  employeeCommissionKpisEndpoint,
  employeeCommissionSummaryEndpoint,
  employeeCommissionSummaryOptionsEndpoint,
} from "../../../shared/employeeCommissionSummary";
import { payrollSummaryEndpoint, payrollSummaryOptionsEndpoint } from "../../../shared/payrollSummaryReport";
import { adminAttendance, attendanceResourcePage } from "./adminAttendance";
import { adminPayroll, isPayrollPath } from "./adminPayroll";
import { adminSalaryAdvances, isSalaryAdvancePath } from "./adminSalaryAdvances";
import { employeeTodayAttendance } from "./attendanceDays";
import type { AttendanceActor } from "./attendanceAccess";
import { listEmployeeShiftAssignments } from "./employeeShiftAssignments";
import type { Env } from "./index";
import {
  canEditEmployee,
  deleteEmployee,
  employeeBranches,
  employeeDirectory,
  employeeEditRequired,
  employeeOverview,
  employeeProfile,
  employeeReferences,
  readEmployee,
  saveEmployee,
  updateEmployeePhoto,
  type EmployeeActor,
  type StoredEmployee,
} from "./employeeRecords";
import {
  manageEmployeeSettings,
  readEmployeeSettings,
} from "./employeeSettings";
import {
  conflict,
  errorResponse,
  missing,
  newId,
  recordId,
  respond,
  sql,
} from "./posApiCore";
import { employeePhotoKey, readEmployeePhoto } from "./employeePhoto";
import { manageEmployeeSalary } from "./employeeSalary";
import { readPrivateImage } from "./workspaceBanner";
import { manageSpaCommissionRates } from "./spaCommissionRates";
import { manageSalaryComponents } from "./payrollComponents";
import { readPayrollSummary, readPayrollSummaryOptions } from "./payrollSummaryReport";
import {
  readEmployeeCommissionDetails,
  readEmployeeCommissionKpis,
  readEmployeeCommissionSummary,
} from "./employeeCommissionSummary";
import { readEmployeeCommissionOptions } from "./employeeCommissionReportSource";

const root = "/api/admin/employees";
const settingsRoute = /^\/settings\/([a-zA-Z]+)(?:\/([a-zA-Z0-9_-]{1,80}))?$/;
const recordRoute = /^\/([a-zA-Z0-9_-]{1,80})(?:\/(photo|basic-salary))?$/;
const profileAttendanceRoute =
  /^\/([a-zA-Z0-9_-]{1,80})\/(shift-assignments|today-attendance)$/;
function categoryFor(
  value: string | undefined,
): EmployeeSettingCategory | undefined {
  return value && Object.hasOwn(employeeSettingCategories, value)
    ? (value as EmployeeSettingCategory)
    : undefined;
}

export function employeeResourcePage(path: string) {
  if (path !== root && !path.startsWith(`${root}/`)) return undefined;
  if (
    path === employeeCommissionSummaryEndpoint ||
    path === employeeCommissionSummaryOptionsEndpoint ||
    path === employeeCommissionDetailsEndpoint ||
    path === employeeCommissionKpisEndpoint
  )
    return "employeeCommissionSummaryReport" as const;
  if (path === payrollSummaryEndpoint || path === payrollSummaryOptionsEndpoint)
    return "payrollSummaryReport" as const;
  if (isPayrollPath(path)) return "employeePayroll" as const;
  if (isSalaryAdvancePath(path)) return "employeeSalaryAdvances" as const;
  const suffix = path.slice(root.length);
  if (suffix === salaryComponentPath) return "employeeSalaryComponents" as const;
  if (suffix === spaCommissionPath) return "employeeSpaCommissionRates" as const;
  const attendance = attendanceResourcePage(suffix);
  if (attendance) return attendance;
  if (suffix === "/overview" || suffix === "/overview/options")
    return "employeeOverview" as const;
  const category = categoryFor(suffix.match(settingsRoute)?.[1]);
  return category
    ? employeeSettingCategories[category]
    : ("employees" as const);
}

async function photo(
  request: Request,
  url: URL,
  env: Env,
  rawDb: D1Database,
  actor: EmployeeActor,
  employee: StoredEmployee,
) {
  const bucket = env.SALE_ATTACHMENTS;
  const key = (id: string) =>
    employeePhotoKey(actor.businessId, employee.id, id);
  if (request.method === "GET") {
    return readEmployeePhoto(bucket, actor.businessId, employee.id, employee.photoId);
  }
  if (request.method !== "PUT" && request.method !== "DELETE")
    return respond({ error: "Method not allowed" }, 405);
  if (!(await canEditEmployee(rawDb, actor, employee.id)))
    employeeEditRequired();
  const expectedRevision = recordId(
    url.searchParams.get("revision"),
    "revision",
  );
  if (expectedRevision !== employee.revision)
    conflict("This employee has changed. Reload and try again.");

  let photoId = null;
  if (request.method === "PUT") {
    const upload = await readPrivateImage(request, employeePhotoMaxBytes);
    if (!upload)
      return respond(
        { error: "Employee photos must be 800 KB or smaller." },
        413,
      );
    photoId = newId("photo");
    await bucket.put(key(photoId), upload.image, {
      httpMetadata: { contentType: upload.contentType },
    });
  }
  let revision: string;
  try {
    revision = await updateEmployeePhoto(rawDb, actor, employee, photoId);
  } catch (error) {
    if (photoId) {
      const current = await sql(
        rawDb,
        "SELECT photo_id AS photoId FROM employee WHERE business_id=? AND id=?",
        actor.businessId,
        employee.id,
      )
        .first<{ photoId: string | null }>()
        .catch(() => undefined);
      if (current !== undefined && current?.photoId !== photoId)
        await bucket.delete(key(photoId)).catch(() => {});
    }
    throw error;
  }
  if (employee.photoId)
    await bucket.delete(key(employee.photoId)).catch(() => {});
  return respond({ revision, hasPhoto: Boolean(photoId) });
}

export async function adminEmployees(
  request: Request,
  url: URL,
  env: Env,
  rawDb: D1Database,
  actor: AttendanceActor,
  readOnly: boolean,
) {
  const db = env.DB;
  const suffix = url.pathname.slice(root.length);
  try {
    if (url.pathname === employeeCommissionKpisEndpoint) {
      if (request.method !== "GET") return respond({ error: "Method not allowed" }, 405);
      return await readEmployeeCommissionKpis(rawDb, actor, url);
    }
    if (url.pathname === employeeCommissionDetailsEndpoint) {
      if (request.method !== "GET") return respond({ error: "Method not allowed" }, 405);
      return await readEmployeeCommissionDetails(rawDb, actor, url);
    }
    if (url.pathname === employeeCommissionSummaryEndpoint || url.pathname === employeeCommissionSummaryOptionsEndpoint) {
      if (request.method !== "GET") return respond({ error: "Method not allowed" }, 405);
      return url.pathname === employeeCommissionSummaryOptionsEndpoint
        ? await readEmployeeCommissionOptions(rawDb, actor)
        : await readEmployeeCommissionSummary(rawDb, actor, url);
    }
    if (url.pathname === payrollSummaryEndpoint || url.pathname === payrollSummaryOptionsEndpoint) {
      if (request.method !== "GET") return respond({ error: "Method not allowed" }, 405);
      return url.pathname === payrollSummaryOptionsEndpoint
        ? await readPayrollSummaryOptions(rawDb, actor)
        : await readPayrollSummary(rawDb, actor, url);
    }
    if (isPayrollPath(url.pathname))
      return await adminPayroll(request, url, rawDb, actor, readOnly);
    if (isSalaryAdvancePath(url.pathname))
      return await adminSalaryAdvances(request, url, rawDb, actor, readOnly);
    if (suffix === salaryComponentPath)
      return await manageSalaryComponents(request, rawDb, actor, readOnly);
    if (suffix === spaCommissionPath)
      return await manageSpaCommissionRates(request, url, db, actor);
    if (attendanceResourcePage(suffix))
      return await adminAttendance(request, url, suffix, {
        db,
        raw: rawDb,
        actor,
        readOnly,
      });
    const setting = suffix.match(settingsRoute);
    const category = categoryFor(setting?.[1]);
    if (category)
      return await manageEmployeeSettings(
        request,
        db,
        actor,
        category,
        setting?.[2],
      );
    if (request.method === "GET") {
      if (suffix === "")
        return await employeeDirectory(db, rawDb, actor, url, readOnly);
      if (suffix === "/overview") return await employeeOverview(db, actor, url);
      if (suffix === "/reporting-managers")
        return await employeeReferences(db, actor, url);
      if (suffix === "/options" || suffix === "/overview/options") {
        const [{ settings }, branches] = await Promise.all([
          readEmployeeSettings(db, actor.businessId),
          employeeBranches(db, actor.businessId),
        ]);
        return respond({ settings, branches });
      }
    }
    if (request.method === "POST" && suffix === "")
      return await saveEmployee(request, db, rawDb, actor, null);
    const profileAttendance = suffix.match(profileAttendanceRoute);
    if (profileAttendance) {
      if (request.method !== "GET")
        return respond({ error: "Method not allowed" }, 405);
      const employee = await readEmployee(
        db,
        actor.businessId,
        profileAttendance[1],
      );
      if (profileAttendance[2] === "today-attendance")
        return await employeeTodayAttendance(
          url,
          { db, raw: rawDb, actor, readOnly },
          employee,
        );
      return await listEmployeeShiftAssignments(
        url,
        { db, raw: rawDb, actor, readOnly },
        employee.id,
      );
    }
    const match = suffix.match(recordRoute);
    if (!match) missing("Employee resource");
    if (match[2] === "basic-salary")
      return await manageEmployeeSalary(request, rawDb, actor, match[1], readOnly);
    const employee = await readEmployee(db, actor.businessId, match[1]);
    if (match[2] === "photo") return await photo(request, url, env, rawDb, actor, employee);
    if (request.method === "PATCH")
      return await saveEmployee(request, db, rawDb, actor, employee);
    if (request.method === "DELETE") {
      await deleteEmployee(
        rawDb,
        actor,
        employee,
        recordId(url.searchParams.get("revision"), "revision"),
      );
      if (employee.photoId)
        await env.SALE_ATTACHMENTS.delete(
          employeePhotoKey(actor.businessId, employee.id, employee.photoId),
        ).catch(() => {});
      return respond({ deleted: true });
    }
    if (request.method === "GET") {
      const profile = await employeeProfile(db, rawDb, actor, employee);
      return respond({ ...profile, canEdit: profile.canEdit && !readOnly });
    }
    return respond({ error: "Method not allowed" }, 405);
  } catch (error) {
    return errorResponse(error);
  }
}
