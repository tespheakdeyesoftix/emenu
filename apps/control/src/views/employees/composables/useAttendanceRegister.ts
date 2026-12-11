import { computed, nextTick, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import {
  attendanceMarks,
  attendanceStatuses,
  type AttendanceDay,
  type AttendanceDayPage,
  type AttendanceMark,
  type AttendanceOptions,
} from "../../../../../../shared/employeeAttendance";
import {
  attendanceBranchChoices,
  attendancePath,
  useAttendanceQuery,
  useAttendanceSave,
} from "./useAttendance";

export type AttendanceFilters = {
  branchId: string;
  workDate: string;
  status: string;
};
type ShiftColumn = AttendanceDayPage["shiftColumns"][number];
type ShiftMark = { shiftId: string; status: AttendanceMark };
const hasLeave = (row: AttendanceDay, shiftId: string) =>
  row.onLeaveAllDay || row.onLeaveShifts.some((shift) => shift.id === shiftId);
export function shiftStatus(row: AttendanceDay, shiftId: string) {
  const mark = row.shifts.find((shift) => shift.shiftId === shiftId)?.status;
  if (!mark && !row.scheduledShiftIds.includes(shiftId)) return "not_scheduled";
  if (hasLeave(row, shiftId)) return "on_leave";
  if (row.dayOff) return "day_off";
  return mark ?? "unmarked";
}
export function canEditAttendanceShift(
  row: AttendanceDay,
  column: ShiftColumn,
) {
  return (
    row.canEdit &&
    !hasLeave(row, column.id) &&
    ((column.isActive &&
      (row.canBackfill || row.scheduledShiftIds.includes(column.id))) ||
      row.shifts.some((shift) => shift.shiftId === column.id))
  );
}
const canBulkMark = (row: AttendanceDay, shiftId: string) =>
  row.canEdit &&
  (row.canBackfill || row.scheduledShiftIds.includes(shiftId)) &&
  !hasLeave(row, shiftId);

export function useAttendanceRegister() {
  const { t } = useI18n();
  const requestedBranch = useRoute().query.branchId;
  const { store, saving, saveError, save } = useAttendanceSave();
  const {
    data: options,
    loading: optionsLoading,
    error: optionsError,
    load: loadOptions,
  } = useAttendanceQuery<AttendanceOptions>(() =>
    attendancePath("/attendance/options"),
  );
  const filters = ref<AttendanceFilters>({
    branchId: typeof requestedBranch === "string" ? requestedBranch : "",
    workDate: "",
    status: "",
  });
  const advancedOpen = ref(false);
  const advancedDraft = ref<AttendanceFilters>({ ...filters.value });
  const search = ref("");
  const appliedSearch = ref("");
  watch(search, (value, _, onCleanup) => {
    const timer = setTimeout(() => {
      appliedSearch.value = value.trim();
    }, 220);
    onCleanup(() => clearTimeout(timer));
  });
  const page = ref(1);
  const pageSize = 25;
  const branches = computed(() => attendanceBranchChoices(options.value));
  const today = computed(() => options.value?.today ?? "");
  const defaultBranch = computed(() =>
    store.preferredBranchId(options.value?.branches ?? []),
  );
  const activeFilterCount = computed(
    () =>
      Number(
        Boolean(
          filters.value.workDate && filters.value.workDate !== today.value,
        ),
      ) +
      Number(
        Boolean(
          filters.value.branchId &&
          filters.value.branchId !== defaultBranch.value,
        ),
      ) +
      Number(Boolean(filters.value.status)),
  );
  const hasFilters = computed(() =>
    Boolean(activeFilterCount.value || search.value.trim()),
  );
  const branch = computed(() =>
    options.value?.branches.find((item) => item.id === filters.value.branchId),
  );
  const templates = computed(() => branch.value?.shifts ?? []);
  const activeTemplates = computed(() =>
    branch.value?.isActive
      ? templates.value.filter((shift) => shift.isActive)
      : [],
  );
  watch(options, (value) => {
    if (!value) return;
    filters.value = {
      ...filters.value,
      branchId: value.branches.some(
        (item) => item.id === filters.value.branchId,
      )
        ? filters.value.branchId
        : defaultBranch.value,
      workDate: filters.value.workDate || value.today,
    };
  });
  const filterKey = () =>
    [
      filters.value.branchId,
      filters.value.workDate,
      filters.value.status,
      appliedSearch.value,
    ].join("|");
  watch(
    filterKey,
    () => {
      page.value = 1;
    },
    { flush: "sync" },
  );
  const { data, loading, error, load } = useAttendanceQuery<AttendanceDayPage>(
    () =>
      filters.value.branchId && filters.value.workDate
        ? attendancePath("/attendance", {
            ...filters.value,
            q: appliedSearch.value,
            page: String(page.value),
            page_size: String(pageSize),
            punches: "0",
          })
        : "",
  );
  const rows = computed(() =>
    (data.value?.rows ?? []).map((row) => ({
      ...row,
      id: row.employee.id,
      avatar: {
        id: row.employee.id,
        employeeName: row.employee.name,
        hasPhoto: row.employee.hasPhoto,
      },
    })),
  );
  const total = computed(() => data.value?.total ?? 0);
  const counts = computed(() => data.value?.counts);
  const shiftColumns = computed(() => data.value?.shiftColumns ?? []);
  const statusOptions = computed(() => [
    { value: "", label: t("attendance.allStatuses") },
    ...attendanceStatuses.map((value) => ({
      value,
      label: t(`attendance.${value}`),
    })),
  ]);
  const selected = ref<string[]>([]);
  const selectable = computed(() =>
    rows.value
      .filter((row) =>
        shiftColumns.value.some(
          (column) => column.isActive && canBulkMark(row, column.id),
        ),
      )
      .map((row) => row.id),
  );
  const canSelect = computed(
    () => Boolean(selectable.value.length) && !loading.value && !error.value,
  );
  const allSelected = computed(
    () =>
      Boolean(selectable.value.length) &&
      selectable.value.every((id) => selected.value.includes(id)),
  );
  const day = ref<AttendanceDay | null>(null);
  const bulkOpen = ref(false);
  const bulkDraft = ref<Record<string, AttendanceMark | "">>({});
  const bulkWholeDayOff = ref(false);
  const bulkMarks = computed(() =>
    attendanceMarks.map((value) => ({
      label: t(`attendance.${value}`),
      value,
    })),
  );
  const unchangedOption = computed(() => ({
    value: "",
    label: t("attendance.leaveUnchanged"),
  }));
  const bulkOptions = computed(() => [
    unchangedOption.value,
    ...bulkMarks.value,
  ]);
  const selectedRows = computed(() =>
    rows.value.filter((row) => row.canEdit && selected.value.includes(row.id)),
  );
  const bulkColumns = computed(() =>
    shiftColumns.value
      .filter((column) => column.isActive)
      .map((column) => ({
        ...column,
        blocked: !selectedRows.value.some((row) => canBulkMark(row, column.id)),
      })),
  );
  const canMarkWholeDay = computed(() =>
    selectedRows.value.every(
      (row) =>
        row.scheduledShiftIds.length > 0 &&
        row.scheduledShiftIds.every((shiftId) => !hasLeave(row, shiftId)),
    ),
  );
  const bulkChanges = computed(() =>
    bulkColumns.value.flatMap((column) => {
      const status = bulkDraft.value[column.id];
      return !column.blocked && status ? [{ shiftId: column.id, status }] : [];
    }),
  );
  const activeCell = ref<{ employeeId: string; shiftId: string } | null>(null);
  watch([filterKey, page], () => {
    selected.value = [];
    day.value = null;
    bulkOpen.value = false;
  });
  watch(data, (value) => {
    if (value && page.value > 1 && !value.rows.length)
      page.value = Math.max(1, Math.ceil(value.total / pageSize));
    selected.value = selected.value.filter((id) =>
      selectable.value.includes(id),
    );
  });
  function clearFilters() {
    search.value = "";
    appliedSearch.value = "";
    filters.value = {
      branchId: defaultBranch.value,
      workDate: today.value,
      status: "",
    };
  }
  function openAdvanced() {
    advancedDraft.value = { ...filters.value };
    advancedOpen.value = true;
  }
  function restoreFilterFocus() {
    if (!advancedOpen.value)
      document.getElementById("attendance-advanced-filters")?.focus();
  }
  function closeAdvanced() {
    advancedOpen.value = false;
    void nextTick(restoreFilterFocus);
  }
  function applyAdvanced() {
    filters.value = { ...advancedDraft.value };
    closeAdvanced();
  }
  function selectAll(value: boolean) {
    selected.value = value ? selectable.value : [];
  }
  function toggle(id: string, value: boolean) {
    selected.value = value
      ? [...new Set([...selected.value, id])]
      : selected.value.filter((item) => item !== id);
  }
  function openBulk() {
    if (!canSelect.value || !selected.value.length || store.isReadOnly) return;
    bulkDraft.value = {};
    bulkWholeDayOff.value = !bulkColumns.value.length && canMarkWholeDay.value;
    saveError.value = "";
    bulkOpen.value = true;
  }
  function markAllShifts(value: unknown) {
    const mark = attendanceMarks.find((status) => status === value);
    bulkDraft.value = Object.fromEntries(
      bulkColumns.value
        .filter((column) => !column.blocked)
        .map((column) => [column.id, mark ?? ""]),
    );
  }
  function setBulkShift(shiftId: string, value: unknown) {
    bulkDraft.value[shiftId] =
      attendanceMarks.find((status) => status === value) ?? "";
  }
  function canMarkShift(row: AttendanceDay, column: ShiftColumn) {
    return !store.isReadOnly && canEditAttendanceShift(row, column);
  }
  const recordFor = (row: AttendanceDay) => ({
    employeeId: row.employee.id,
    revision: row.revision,
  });
  const wholeDayOff = computed(
    () => bulkWholeDayOff.value && canMarkWholeDay.value,
  );
  const bulkRecords = computed(() =>
    wholeDayOff.value
      ? selectedRows.value.map(recordFor)
      : selectedRows.value.flatMap((row) => {
          const shiftMarks = bulkChanges.value.filter((mark) =>
            canBulkMark(row, mark.shiftId),
          );
          return shiftMarks.length ? [{ ...recordFor(row), shiftMarks }] : [];
        }),
  );
  function saveMarks(
    records: (ReturnType<typeof recordFor> & { shiftMarks?: ShiftMark[] })[],
    wholeDayOff = false,
  ) {
    return save(attendancePath("/attendance/bulk"), "POST", {
      branchId: filters.value.branchId,
      workDate: filters.value.workDate,
      backfill: rows.value.some(
        (row) =>
          row.canBackfill &&
          records.some((record) => record.employeeId === row.id),
      ),
      records,
      ...(wholeDayOff ? { mark: "day_off", marksOnly: true } : {}),
    });
  }
  async function markShift(
    row: AttendanceDay,
    column: ShiftColumn,
    status: AttendanceMark,
  ) {
    if (
      loading.value ||
      saving.value ||
      !canMarkShift(row, column) ||
      shiftStatus(row, column.id) === status
    )
      return;
    activeCell.value = { employeeId: row.employee.id, shiftId: column.id };
    try {
      if (
        await saveMarks([
          { ...recordFor(row), shiftMarks: [{ shiftId: column.id, status }] },
        ])
      )
        await load();
    } finally {
      activeCell.value = null;
    }
  }
  async function refresh() {
    selected.value = [];
    if (optionsError.value || !options.value) await loadOptions();
    else await load();
  }
  async function submitBulk() {
    if (!bulkRecords.value.length) return;
    if (await saveMarks(bulkRecords.value, wholeDayOff.value)) {
      bulkOpen.value = false;
      await refresh();
    }
  }
  return {
    store,
    branches,
    filters,
    today,
    search,
    activeFilterCount,
    hasFilters,
    clearFilters,
    statusOptions,
    advancedOpen,
    advancedDraft,
    openAdvanced,
    closeAdvanced,
    applyAdvanced,
    restoreFilterFocus,
    page,
    pageSize,
    rows,
    total,
    counts,
    shiftColumns,
    loading,
    error,
    load,
    optionsLoading,
    optionsError,
    loadOptions,
    activeTemplates,
    selected,
    selectable,
    canSelect,
    allSelected,
    selectAll,
    toggle,
    day,
    bulkOpen,
    bulkDraft,
    bulkWholeDayOff,
    bulkOptions,
    bulkColumns,
    bulkRecords,
    canMarkWholeDay,
    activeCell,
    markAllShifts,
    setBulkShift,
    shiftStatus,
    canMarkShift,
    markShift,
    openBulk,
    submitBulk,
    saving,
    saveError,
    refresh,
  };
}
