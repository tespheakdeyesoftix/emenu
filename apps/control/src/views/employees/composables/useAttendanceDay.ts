import { computed, ref } from "vue";
import { useI18n } from "vue-i18n";
import {
  attendanceMarks,
  type AttendanceDay,
  type AttendanceMark,
  type ShiftTemplate,
} from "../../../../../../shared/employeeAttendance";
import { attendancePath, useAttendanceSave } from "./useAttendance";

type ShiftDraft = {
  shiftId: string;
  name: string;
  status: AttendanceMark | "";
  note: string | null;
  editable: boolean;
  onLeave: boolean;
};

export function useAttendanceDay(props: {
  day: AttendanceDay;
  workDate: string;
  branchId: string;
  activeTemplates: ShiftTemplate[];
}) {
  const { t } = useI18n();
  const { saving, saveError, save } = useAttendanceSave();
  const dayOff = ref(props.day.dayOff);
  const note = ref(props.day.note ?? "");
  const rows = new Map<string, ShiftDraft>();
  for (const template of props.activeTemplates.filter(
    (shift) =>
      props.day.canBackfill || props.day.scheduledShiftIds.includes(shift.id),
  ))
    rows.set(template.id, {
      shiftId: template.id,
      name: template.name,
      status: "",
      note: null,
      editable: true,
      onLeave: false,
    });
  for (const shift of props.day.shifts)
    rows.set(shift.shiftId, {
      shiftId: shift.shiftId,
      name: shift.name,
      status: shift.status,
      note: shift.note,
      editable: true,
      onLeave: false,
    });
  for (const leave of props.day.onLeaveShifts) {
    const prior = rows.get(leave.id);
    if (!prior) continue;
    rows.set(leave.id, {
      shiftId: leave.id,
      name: leave.name,
      status: prior?.status ?? "",
      note: prior?.note ?? null,
      editable: false,
      onLeave: true,
    });
  }
  const shifts = ref([...rows.values()]);
  const canMarkDayOff = computed(
    () =>
      dayOff.value ||
      ((props.day.scheduledShiftIds.length > 0 ||
        props.day.shifts.length > 0) &&
        !props.day.onLeaveAllDay &&
        !shifts.value.some((shift) => shift.onLeave)),
  );
  const markChoices = computed(() => [
    { value: "", label: t("attendance.unmarked") },
    ...attendanceMarks.map((value) => ({
      label: t(`attendance.${value}`),
      value,
    })),
  ]);
  const canSave = computed(
    () =>
      props.day.canEdit &&
      (dayOff.value ||
        Boolean(props.day.revision) ||
        shifts.value.some((shift) => shift.status)),
  );
  function submit() {
    return save(attendancePath("/attendance"), "PUT", {
      branchId: props.branchId,
      workDate: props.workDate,
      employeeId: props.day.employee.id,
      revision: props.day.revision,
      dayOff: dayOff.value,
      marksOnly: true,
      backfill: props.day.canBackfill,
      note: note.value,
      shifts: dayOff.value
        ? []
        : shifts.value
            .filter((shift) => shift.status)
            .map(({ shiftId, status, note }) => ({ shiftId, status, note })),
    });
  }
  return {
    dayOff,
    note,
    shifts,
    markChoices,
    canMarkDayOff,
    canSave,
    saving,
    saveError,
    submit,
  };
}
