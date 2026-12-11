import type {
  EmployeeBranch,
  EmployeeReference,
  EmployeeSetting,
} from "./employees";

export const attendanceMarks = ["present", "absent", "day_off"] as const;
export const attendanceStatuses = [
  ...attendanceMarks,
  "on_leave",
  "unmarked",
  "not_scheduled",
] as const;
export const shiftWeekdays = [
  "mon",
  "tue",
  "wed",
  "thu",
  "fri",
  "sat",
  "sun",
] as const;
export type ShiftWeekday = (typeof shiftWeekdays)[number];
export const maxBulkShiftEmployees = 100;
export const punchTypes = ["check_in", "check_out"] as const;
export const leaveScopes = ["full_day", "shift"] as const;
export const leaveStatuses = [
  "pending",
  "approved",
  "rejected",
  "cancelled",
] as const;
export type AttendanceMark = (typeof attendanceMarks)[number];
export type PunchType = (typeof punchTypes)[number];
export type LeaveScope = (typeof leaveScopes)[number];
export type LeaveStatus = (typeof leaveStatuses)[number];
export type AttendanceStatus = (typeof attendanceStatuses)[number];

export type ShiftTemplate = {
  id: string;
  name: string;
  startTime: string;
  endTime: string;
  endsNextDay: boolean;
  isActive: boolean;
};

export type AttendanceOptions = {
  branches: (EmployeeBranch & { shifts: ShiftTemplate[] })[];
  timezone: string;
  today: string;
};

export type AttendancePunch = {
  id: string;
  type: PunchType;
  occurredAt: string;
};
export type AttendanceLogEntry = Omit<
  AttendancePunch,
  "type" | "occurredAt"
> & {
  shiftId: string;
  type: PunchType | "void";
  occurredAt: string | null;
  recordedByUserId: string | null;
  createdAt: string;
  correctionOfId: string | null;
  note: string | null;
};

export type AttendanceShift = {
  id: string;
  shiftId: string;
  name: string;
  scheduledStartAt: string;
  scheduledEndAt: string;
  status: AttendanceMark;
  note: string | null;
  punches: AttendancePunch[];
  workedMinutes: number;
  missingCheckout: boolean;
};

export type AttendanceDay = {
  employee: EmployeeReference & { hasPhoto: boolean };
  revision: string | null;
  canEdit: boolean;
  canBackfill: boolean;
  status: AttendanceStatus;
  dayOff: boolean;
  note: string | null;
  checkInTime: string | null;
  checkOutTime: string | null;
  isLateCheckIn: boolean | null;
  isEarlyCheckOut: boolean | null;
  shifts: AttendanceShift[];
  scheduledShiftIds: string[];
  onLeaveShifts: { id: string; name: string }[];
  onLeaveAllDay: boolean;
  history: AttendanceLogEntry[];
};

export type EmployeeShiftAssignment = {
  id: string;
  employee: EmployeeReference;
  branch: { id: string; name: string };
  shiftId: string;
  shiftName: string;
  weekdays: ShiftWeekday[];
  effectiveFrom: string;
  effectiveTo: string | null;
  retiredOn: string | null;
  revision: string;
  canEdit: boolean;
};

export type EmployeeShiftAssignmentPage = {
  assignments: EmployeeShiftAssignment[];
  page: number;
  total: number;
};

export type EmployeeShiftBulkResult = { saved: number; skipped: number };

export type AttendanceDayPage = {
  branchId: string;
  rows: AttendanceDay[];
  page: number;
  total: number;
  counts: Record<AttendanceStatus | "total", number>;
  shiftColumns: { id: string; name: string; isActive: boolean }[];
};

export type AttendanceSummary = {
  workDate: string;
  branchCount: number;
  counts: AttendanceDayPage["counts"];
};

export type PayrollAttendanceCounts = Record<
  string,
  { present: number; absent: number }
>;

export type PayrollAttendanceMonth = {
  templates: ShiftTemplate[];
  shiftColumns: AttendanceDayPage["shiftColumns"];
  days: { date: string; day: AttendanceDay }[];
};

export type EmployeeTodayAttendance = {
  workDate: string;
  branch: { id: string; name: string };
  status: AttendanceStatus;
};

export type LeaveRequest = {
  id: string;
  revision: string;
  employee: EmployeeReference;
  branches: { id: string; name: string }[];
  scope: LeaveScope;
  fromDate: string;
  toDate: string;
  shiftId: string | null;
  shiftName: string | null;
  leaveTypeId: string | null;
  reason: string | null;
  status: LeaveStatus;
  requestedByUserId: string | null;
  reviewedByUserId: string | null;
  reviewedAt: string | null;
  reviewNote: string | null;
  cancelledByUserId: string | null;
  cancelledAt: string | null;
  cancellationNote: string | null;
  createdAt: string;
};

export type LeaveOptions = AttendanceOptions & {
  leaveTypes: EmployeeSetting[];
};
