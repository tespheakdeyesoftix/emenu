import { computed, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import {
  attendanceMarks,
  type AttendanceMark,
  type PayrollAttendanceMonth,
} from "../../../../../../shared/employeeAttendance";
import {
  payrollEndpoint,
  type PayrollPayslip,
  type PayrollRun,
} from "../../../../../../shared/employeePayroll";
import {
  attendancePath,
  useAttendanceQuery,
  useAttendanceSave,
} from "./useAttendance";
import { canEditAttendanceShift, shiftStatus } from "./useAttendanceRegister";

type Day = PayrollAttendanceMonth["days"][number];
type Shift = PayrollAttendanceMonth["shiftColumns"][number];

export function usePayrollAttendance(
  props: { payslip: PayrollPayslip; run: PayrollRun },
  adjusted: () => void,
) {
  const { t } = useI18n();
  const { store, saving, saveError, save } = useAttendanceSave();
  const { data, error, loading, load } =
    useAttendanceQuery<PayrollAttendanceMonth>(
      () =>
        `${payrollEndpoint}/${encodeURIComponent(props.run.id)}/payslips/${encodeURIComponent(props.payslip.id)}/attendance`,
    );
  const allowAdjust = computed(
    () => !store.isReadOnly && store.canAccessPage("employeeAttendance"),
  );
  const busy = computed(() => loading.value || saving.value);
  const selected = ref<string[]>([]);
  const activeCell = ref<{ date: string; shiftId: string }>();
  const bulkShift = ref("");
  const bulkMark = ref<AttendanceMark | "">("");

  const selectable = computed(() =>
    (data.value?.days ?? []).filter((row) =>
      data.value?.shiftColumns.some((shift) => editable(row, shift)),
    ),
  );
  const selectableDates = computed(
    () => new Set(selectable.value.map(({ date }) => date)),
  );
  const selectedDays = computed(() =>
    selectable.value.filter(({ date }) => selected.value.includes(date)),
  );
  const allSelected = computed(
    () =>
      selectable.value.length > 0 &&
      selectedDays.value.length === selectable.value.length,
  );
  const compatibleShifts = computed(() =>
    selectedDays.value.length
      ? (data.value?.shiftColumns ?? []).filter((shift) =>
          selectedDays.value.every((row) => editable(row, shift)),
        )
      : [],
  );
  const shiftOptions = computed(() => [
    { label: t("payroll.chooseAttendanceShift"), value: "" },
    ...compatibleShifts.value.map(({ id, name }) => ({
      label: name,
      value: id,
    })),
  ]);
  const markOptions = computed(() => [
    { label: t("payroll.chooseAttendanceMark"), value: "" },
    ...attendanceMarks.map((value) => ({
      label: t(`attendance.${value}`),
      value,
    })),
  ]);
  const bulkRows = computed(() =>
    bulkShift.value && bulkMark.value
      ? selectedDays.value.filter(
          ({ day }) => shiftStatus(day, bulkShift.value) !== bulkMark.value,
        )
      : [],
  );

  watch(selectableDates, (dates) => {
    selected.value = selected.value.filter((date) => dates.has(date));
  });
  watch(compatibleShifts, (shifts) => {
    if (shifts.length === 1) bulkShift.value = shifts[0].id;
    else if (!shifts.some(({ id }) => id === bulkShift.value))
      bulkShift.value = "";
  });

  function editable(row: Day, shift: Shift) {
    return allowAdjust.value && canEditAttendanceShift(row.day, shift);
  }

  function toggle(date: string, checked: boolean) {
    if (!selectableDates.value.has(date) || busy.value) return;
    selected.value = checked
      ? [...new Set([...selected.value, date])]
      : selected.value.filter((value) => value !== date);
  }

  function toggleAll(checked: boolean) {
    if (busy.value) return;
    selected.value = checked ? [...selectableDates.value] : [];
  }

  async function saveMarks(
    rows: Day[],
    shiftId: string,
    status: AttendanceMark,
  ) {
    const saved = await save(attendancePath("/attendance/bulk-dates"), "POST", {
      branchId: props.payslip.branchId,
      employeeId: props.payslip.employeeId,
      shiftId,
      status,
      dates: rows.map(({ date, day }) => ({
        workDate: date,
        revision: day.revision,
      })),
    });
    if (!saved) return false;
    await load();
    adjusted();
    return true;
  }

  async function markShift(row: Day, shift: Shift, status: AttendanceMark) {
    if (
      busy.value ||
      !editable(row, shift) ||
      shiftStatus(row.day, shift.id) === status
    )
      return;
    activeCell.value = { date: row.date, shiftId: shift.id };
    try {
      await saveMarks([row], shift.id, status);
    } finally {
      activeCell.value = undefined;
    }
  }

  async function applyBulk() {
    if (
      busy.value ||
      !bulkRows.value.length ||
      !bulkMark.value ||
      !compatibleShifts.value.some(({ id }) => id === bulkShift.value)
    )
      return;
    if (await saveMarks(bulkRows.value, bulkShift.value, bulkMark.value)) {
      selected.value = [];
      bulkMark.value = "";
    }
  }

  return {
    data,
    error,
    loading,
    saveError,
    saving,
    allowAdjust,
    busy,
    selected,
    activeCell,
    selectableDates,
    selectedDays,
    allSelected,
    bulkShift,
    bulkMark,
    compatibleShifts,
    shiftOptions,
    markOptions,
    bulkRows,
    toggle,
    toggleAll,
    editable,
    markShift,
    applyBulk,
  };
}
