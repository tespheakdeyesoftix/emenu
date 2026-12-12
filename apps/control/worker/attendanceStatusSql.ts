// These predicates use the employee and attendance-day aliases e and a.
export const approvedAttendanceLeave = `WITH approved_leave AS (
  SELECT r.employee_id,r.shift_id,r.shift_name FROM leave_request r
  JOIN leave_request_branches b ON b.business_id=r.business_id AND b.leave_request_id=r.id
  WHERE r.business_id=?1 AND b.branch_id=?2 AND r.from_date<=?3 AND r.to_date>=?3 AND r.status='approved'
)`;

export const recordedAttendancePresent = `EXISTS (
  SELECT 1 FROM attendance_shift s WHERE s.business_id=e.business_id AND s.attendance_id=a.id
    AND s.is_recorded=1 AND s.status='present'
)`;

export const approvedFullDayLeave = `EXISTS (
  SELECT 1 FROM approved_leave l WHERE l.employee_id=e.id AND l.shift_id IS NULL
)`;

export function recordedAttendanceAbsentWith(approvedShiftLeave: string) {
  return `EXISTS (
  SELECT 1 FROM attendance_shift s WHERE s.business_id=e.business_id AND s.attendance_id=a.id
    AND s.is_recorded=1 AND s.status='absent' AND s.day_off=0
    AND NOT (${approvedShiftLeave})
)`;
}

export const recordedAttendanceAbsent = recordedAttendanceAbsentWith(`EXISTS (
  SELECT 1 FROM approved_leave l WHERE l.employee_id=e.id AND l.shift_id=s.shift_id
)`);

export const recordedAttendanceDayOff = `EXISTS (
  SELECT 1 FROM attendance_shift s WHERE s.business_id=e.business_id AND s.attendance_id=a.id
    AND s.is_recorded=1 AND s.day_off=1
)`;

const payrollApprovedLeave = `SELECT 1 FROM leave_request r JOIN leave_request_branches b
  ON b.business_id=r.business_id AND b.leave_request_id=r.id AND b.branch_id=a.branch_id
  WHERE r.business_id=a.business_id AND r.employee_id=a.employee_id AND r.status='approved'
    AND r.from_date<=a.work_date AND r.to_date>=a.work_date`;

export const recordedPayrollAttendanceStatus = `CASE
  WHEN a.day_off=1 THEN 'day_off'
  WHEN ${recordedAttendancePresent} THEN 'present'
  WHEN EXISTS (${payrollApprovedLeave} AND r.shift_id IS NULL) THEN 'on_leave'
  WHEN ${recordedAttendanceAbsentWith(`EXISTS (${payrollApprovedLeave} AND r.shift_id=s.shift_id)`)}
    THEN 'absent'
  END`;
