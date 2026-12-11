import { computed, ref, watch } from "vue";
import { toast } from "frappe-ui";
import { useI18n } from "vue-i18n";
import {
  maxBulkShiftEmployees,
  type AttendanceOptions,
  type EmployeeShiftAssignment,
  type EmployeeShiftBulkResult,
  type ShiftWeekday,
} from "../../../../../../shared/employeeAttendance";
import type { EmployeeReference } from "../../../../../../shared/employees";
import {
  attendancePath,
  useAttendanceQuery,
  useAttendanceSave,
} from "./useAttendance";

export const shiftAssignmentsPath = "/attendance/shift-assignments";
type AssignedEmployee = EmployeeReference & { branchIds: string[] };
type Draft = {
  branchId: string;
  employeeId: string;
  shiftIds: string[];
  weekdays: ShiftWeekday[];
  effectiveFrom: string;
  effectiveTo: string;
  existing?: EmployeeShiftAssignment;
};

export function useEmployeeShiftAssignments({
  options,
  branchId,
  employee,
  onSaved,
}: {
  options: () => AttendanceOptions | undefined;
  branchId: () => string;
  employee: () => AssignedEmployee | undefined;
  onSaved: (branch: string) => void;
}) {
  const { t } = useI18n();
  const { store, saving, saveError, save } = useAttendanceSave();
  const activeBranches = computed(() => {
    const assigned = employee();
    return (
      options()?.branches.filter(
        (branch) =>
          branch.isActive &&
          (!assigned || assigned.branchIds.includes(branch.id)),
      ) ?? []
    );
  });
  const assignmentBranches = computed(() =>
    activeBranches.value.filter((branch) =>
      branch.shifts.some((shift) => shift.isActive),
    ),
  );
  const today = computed(() => options()?.today ?? "");

  const draft = ref<Draft | null>(null);
  const ending = ref(false);
  const bulk = ref(false);
  const allEmployees = ref(false);
  const selectedEmployees = ref<EmployeeReference[]>([]);
  const excludedEmployeeIds = ref<string[]>([]);
  const bulkNotice = ref("");
  const employeeQuery = ref("");
  const peoplePage = ref(1);
  watch(
    employeeQuery,
    () => {
      peoplePage.value = 1;
    },
    { flush: "sync" },
  );
  const pickedEmployee = ref<EmployeeReference>();
  const selectableBranches = computed(() =>
    assignmentBranches.value.map((branch) => ({
      value: branch.id,
      label: branch.name,
    })),
  );
  const selectedBranch = computed(() =>
    activeBranches.value.find((branch) => branch.id === draft.value?.branchId),
  );
  const shiftOptions = computed(
    () => selectedBranch.value?.shifts.filter((shift) => shift.isActive) ?? [],
  );
  const branchWithoutShifts = computed(() => {
    if (!draft.value || draft.value.existing) return;
    const requested = activeBranches.value.find(
      (branch) => branch.id === branchId(),
    );
    if (
      requested &&
      !assignmentBranches.value.some((branch) => branch.id === requested.id)
    )
      return requested;
    if (!shiftOptions.value.length) return selectedBranch.value;
  });
  const people = useAttendanceQuery<{
    employees: EmployeeReference[];
    hasMore: boolean;
  }>(() =>
    draft.value &&
    !draft.value.existing &&
    !employee() &&
    draft.value.branchId &&
    shiftOptions.value.length
      ? attendancePath(`${shiftAssignmentsPath}/people`, {
          branchId: draft.value.branchId,
          q: employeeQuery.value,
          ...(bulk.value
            ? { page: String(peoplePage.value), page_size: "10" }
            : {}),
        })
      : "",
  );
  const employeeOptions = computed(() => {
    const employees = [...(people.data.value?.employees ?? [])];
    if (
      pickedEmployee.value &&
      !employees.some((employee) => employee.id === pickedEmployee.value?.id)
    )
      employees.push(pickedEmployee.value);
    return employees.map((employee) => ({
      value: employee.id,
      label: `${employee.name} · ${employee.code}`,
    }));
  });
  const canCreate = computed(
    () => !store.isReadOnly && Boolean(activeBranches.value.length),
  );
  const canEdit = computed(
    () =>
      !store.isReadOnly &&
      Boolean(draft.value && (draft.value.existing?.canEdit ?? true)),
  );
  const submitHint = computed(() => {
    const form = draft.value;
    if (!form || !canEdit.value || ending.value) return "";
    if (!form.branchId) return t("employee.chooseBranch");
    if (
      !(bulk.value
        ? allEmployees.value || selectedEmployees.value.length
        : form.employeeId)
    )
      return t("attendance.assignmentChooseEmployee");
    if (
      !form.shiftIds.length ||
      (!form.existing &&
        !form.shiftIds.every((id) =>
          shiftOptions.value.some((shift) => shift.id === id),
        ))
    )
      return t("attendance.selectShift");
    if (!form.weekdays.length) return t("attendance.assignmentChooseWeekday");
    if (!form.effectiveFrom) return t("attendance.assignmentChooseStart");
    if (form.effectiveTo && form.effectiveTo < form.effectiveFrom)
      return t("attendance.assignmentDateOrder");
    return "";
  });
  const canSubmit = computed(
    () => canEdit.value && !ending.value && !submitHint.value,
  );
  const canEnd = computed(
    () =>
      canEdit.value &&
      Boolean(
        draft.value?.existing &&
        (!draft.value.existing.effectiveTo ||
          draft.value.existing.effectiveTo >= today.value),
      ),
  );

  function open(existing?: EmployeeShiftAssignment) {
    if (!existing && !canCreate.value) return;
    const branches = assignmentBranches.value.length
      ? assignmentBranches.value
      : activeBranches.value;
    const currentBranch = branches.some((branch) => branch.id === branchId())
      ? branchId()
      : store.preferredBranchId(branches);
    saveError.value = "";
    bulkNotice.value = "";
    ending.value = false;
    bulk.value = false;
    clearEmployeeSelection();
    peoplePage.value = 1;
    employeeQuery.value = "";
    pickedEmployee.value = existing?.employee ?? employee();
    draft.value = {
      branchId: existing?.branch.id ?? currentBranch,
      employeeId: pickedEmployee.value?.id ?? "",
      shiftIds: existing ? [existing.shiftId] : [],
      weekdays: existing ? [...existing.weekdays] : [],
      effectiveFrom: existing?.effectiveFrom ?? today.value,
      effectiveTo: existing?.effectiveTo ?? "",
      existing,
    };
  }
  function openBulk() {
    if (!canCreate.value) return;
    open();
    bulk.value = true;
  }
  function setBranch(branch: unknown) {
    if (
      !draft.value ||
      draft.value.existing ||
      typeof branch !== "string" ||
      !assignmentBranches.value.some((option) => option.id === branch) ||
      branch === draft.value.branchId
    )
      return;
    draft.value.branchId = branch;
    draft.value.employeeId = employee()?.id ?? "";
    draft.value.shiftIds = [];
    saveError.value = "";
    bulkNotice.value = "";
    pickedEmployee.value = undefined;
    clearEmployeeSelection();
    peoplePage.value = 1;
    employeeQuery.value = "";
  }
  function clearEmployeeSelection() {
    allEmployees.value = false;
    selectedEmployees.value = [];
    excludedEmployeeIds.value = [];
  }
  function selectAllEmployees() {
    if (allEmployees.value) {
      clearEmployeeSelection();
    } else {
      selectedEmployees.value = [];
      allEmployees.value = true;
    }
  }
  function toggleBulkEmployee(employee: EmployeeReference, selected: boolean) {
    if (allEmployees.value) {
      const exclusions = new Set(excludedEmployeeIds.value);
      if (selected) exclusions.delete(employee.id);
      else exclusions.add(employee.id);
      excludedEmployeeIds.value = [...exclusions];
      return;
    }
    if (!selected)
      selectedEmployees.value = selectedEmployees.value.filter(
        (item) => item.id !== employee.id,
      );
    else if (
      selectedEmployees.value.length < maxBulkShiftEmployees &&
      !selectedEmployees.value.some((item) => item.id === employee.id)
    )
      selectedEmployees.value = [...selectedEmployees.value, employee];
  }
  function pickEmployee(value: unknown) {
    if (!draft.value) return;
    pickedEmployee.value =
      people.data.value?.employees.find((employee) => employee.id === value) ??
      (pickedEmployee.value?.id === value ? pickedEmployee.value : undefined);
    draft.value.employeeId = pickedEmployee.value?.id ?? "";
  }
  function close() {
    if (!saving.value) draft.value = null;
  }
  async function submit() {
    if (
      saving.value ||
      !draft.value ||
      (ending.value ? !canEnd.value : !canSubmit.value)
    )
      return;
    bulkNotice.value = "";
    const {
      branchId: target,
      employeeId,
      existing,
      effectiveTo,
      ...schedule
    } = draft.value;
    const isBulk = bulk.value;
    const employeeSelection = !isBulk
      ? { employeeId }
      : allEmployees.value
        ? { allEmployees: true, excludedEmployeeIds: excludedEmployeeIds.value }
        : {
            employeeIds: selectedEmployees.value.map((employee) => employee.id),
          };
    const path = attendancePath(
      `${shiftAssignmentsPath}${existing ? `/${existing.id}` : isBulk ? "/bulk" : ""}`,
      {
        branchId: target,
      },
    );
    const input = ending.value
      ? { action: "end", revision: existing?.revision }
      : {
          ...schedule,
          ...employeeSelection,
          effectiveTo: effectiveTo || null,
          revision: existing?.revision,
        };
    const result = await save<EmployeeShiftBulkResult>(
      path,
      existing ? "PATCH" : "POST",
      input,
    );
    if (!result) return;
    if (isBulk) {
      const { saved, skipped } = result;
      if (!saved) {
        bulkNotice.value = t("attendance.bulkShiftsAllSkipped");
        return;
      }
      if (skipped)
        toast.warning(
          t("attendance.bulkShiftsPartiallySaved", { saved, skipped }),
        );
      else toast.success(t("attendance.bulkShiftSaved", { count: saved }));
    }
    draft.value = null;
    onSaved(target);
  }
  return {
    store,
    today,
    draft,
    ending,
    bulk,
    allEmployees,
    selectedEmployees,
    excludedEmployeeIds,
    bulkNotice,
    employeeQuery,
    peoplePage,
    selectableBranches,
    selectedBranch,
    branchWithoutShifts,
    shiftOptions,
    people,
    employeeOptions,
    canCreate,
    canEdit,
    canSubmit,
    submitHint,
    canEnd,
    saving,
    saveError,
    open,
    openBulk,
    setBranch,
    pickEmployee,
    selectAllEmployees,
    toggleBulkEmployee,
    close,
    submit,
  };
}
