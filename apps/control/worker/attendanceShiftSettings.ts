import type { ShiftTemplate } from "../../../shared/employeeAttendance";
import {
  chooseAttendanceBranch,
  requireAttendanceOwner,
  shiftsIn,
  timeValue,
  type AttendanceContext,
} from "./attendanceAccess";
import {
  bodyOf,
  boolean,
  conflict,
  digest,
  invalid,
  missing,
  newId,
  respond,
  sql,
  string,
} from "./posApiCore";

export async function manageAttendanceShifts(
  request: Request,
  url: URL,
  context: AttendanceContext,
  id?: string,
) {
  const { actor, raw } = context;
  requireAttendanceOwner(actor);
  const branch = await chooseAttendanceBranch(
    context,
    url.searchParams.get("branchId"),
  );
  const items = shiftsIn(branch.encoded);
  const revision = await digest(branch.encoded);
  if (request.method === "GET" && !id) return respond({ items, revision });
  if (request.method !== (id ? "PATCH" : "POST"))
    return respond({ error: "Method not allowed" }, 405);

  const body = await bodyOf(request);
  if (body.revision !== revision)
    conflict("Shift settings changed. Refresh and try again.");
  const existing = items.find((item) => item.id === id);
  if (id && !existing) missing("Shift");
  const shift: ShiftTemplate = {
    id: id ?? newId("ash"),
    name: string(body.name, "shift name"),
    startTime: timeValue(body.startTime),
    endTime: timeValue(body.endTime),
    endsNextDay: boolean(body.endsNextDay, "next-day flag"),
    isActive: boolean(body.isActive, "active flag"),
  };
  if (
    shift.endsNextDay
      ? shift.endTime > shift.startTime
      : shift.endTime <= shift.startTime
  )
    invalid("Shift duration must be between one minute and 24 hours.");
  if (!existing && items.length >= 100)
    invalid("A branch can have up to 100 shift templates.");
  if (
    items.some(
      (item) =>
        item.id !== id && item.name.toLowerCase() === shift.name.toLowerCase(),
    )
  )
    conflict("A shift with this name already exists at this branch.");
  const updated = items.map((item) => (item.id === id ? shift : item));
  if (!existing) updated.push(shift);
  const encoded = JSON.stringify({
    ...JSON.parse(branch.encoded),
    shifts: updated,
  });
  const result = await sql(
    raw,
    `UPDATE branches SET attendance_settings_json=?
    WHERE business_id=? AND id=? AND attendance_settings_json=? AND EXISTS (
      SELECT 1 FROM memberships WHERE business_id=? AND user_id=? AND role='owner')`,
    encoded,
    actor.businessId,
    branch.id,
    branch.encoded,
    actor.businessId,
    actor.userId,
  ).run();
  if (!result.meta.changes)
    conflict("Shift settings or your access changed. Refresh and try again.");
  return respond(
    { items: updated, revision: await digest(encoded) },
    id ? 200 : 201,
  );
}
