import { computed, ref, watch } from "vue";
import { toast } from "frappe-ui";
import { useI18n } from "vue-i18n";
import {
  maxBulkShiftEmployees,
  type AttendanceOptions,
  type EmployeeShiftAssignment,
  type EmployeeShiftAssignmentPage,
  type ShiftWeekday,
} from "../../../../../shared/employeeAttendance";
import type { EmployeeReference } from "../../../../../shared/employees";
import {
  attendanceBranchChoices,
  attendancePath,
  useAttendanceQuery,
  useAttendanceSave,
} from "./useAttendance";

const root = "/attendance/shift-assignments";
type Draft = {
  branchId: string;
  employeeId: string;
  shiftIds: string[];
  weekdays: ShiftWeekday[];
  effectiveFrom: string;
  effectiveTo: string;
  existing?: EmployeeShiftAssignment;
};

export function useEmployeeShiftAssignments() {
  const { t } = useI18n();
  const { store, saving, saveError, save } = useAttendanceSave();
  const options = useAttendanceQuery<AttendanceOptions>(() =>
    attendancePath(`${root}/options`),
  );
  const branches = computed(() => attendanceBranchChoices(options.data.value));
  const activeBranches = computed(
    () =>
      options.data.value?.branches.filter((branch) => branch.isActive) ?? [],
  );
  const branchId = ref("");
  const search = ref("");
  const page = ref(1);
  const pageSize = 25;
  const today = computed(() => options.data.value?.today ?? "");
  watch(options.data, (value) => {
    if (!value?.branches.some((branch) => branch.id === branchId.value))
      branchId.value = store.preferredBranchId(value?.branches ?? []);
  });
  watch(
    [branchId, search],
    () => {
      page.value = 1;
    },
    { flush: "sync" },
  );
  const directory = useAttendanceQuery<EmployeeShiftAssignmentPage>(() =>
    branchId.value
      ? attendancePath(root, {
          branchId: branchId.value,
          q: search.value,
          page: String(page.value),
          page_size: String(pageSize),
        })
      : "",
  );
  const rows = computed(() => directory.data.value?.assignments ?? []);
  const total = computed(() => directory.data.value?.total ?? 0);

  const draft = ref<Draft | null>(null);
  const ending = ref(false);
  const bulk = ref(false);
  const selectedEmployees = ref<EmployeeReference[]>([]);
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
    activeBranches.value.map((branch) => ({
      value: branch.id,
      label: branch.name,
    })),
  );
  const shiftOptions = computed(
    () =>
      activeBranches.value
        .find((branch) => branch.id === draft.value?.branchId)
        ?.shifts.filter((shift) => shift.isActive) ?? [],
  );
  const people = useAttendanceQuery<{
    employees: EmployeeReference[];
    hasMore: boolean;
  }>(() =>
    draft.value && !draft.value.existing && draft.value.branchId
      ? attendancePath(`${root}/people`, {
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
  const canSubmit = computed(() => {
    const form = draft.value;
    return Boolean(
      canEdit.value &&
      form?.branchId &&
      (bulk.value ? selectedEmployees.value.length : form.employeeId) &&
      form.shiftIds.length &&
      form.weekdays.length &&
      form.effectiveFrom &&
      (!form.effectiveTo || form.effectiveFrom <= form.effectiveTo),
    );
  });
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
    const currentBranch = activeBranches.value.some(
      (branch) => branch.id === branchId.value,
    )
      ? branchId.value
      : store.preferredBranchId(activeBranches.value);
    saveError.value = "";
    ending.value = false;
    bulk.value = false;
    selectedEmployees.value = [];
    peoplePage.value = 1;
    employeeQuery.value = "";
    pickedEmployee.value = existing?.employee;
    draft.value = {
      branchId: existing ? branchId.value : currentBranch,
      employeeId: existing?.employee.id ?? "",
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
      branch === draft.value.branchId
    )
      return;
    draft.value.branchId = branch;
    draft.value.employeeId = "";
    draft.value.shiftIds = [];
    pickedEmployee.value = undefined;
    selectedEmployees.value = [];
    peoplePage.value = 1;
    employeeQuery.value = "";
  }
  function toggleBulkEmployee(employee: EmployeeReference, selected: boolean) {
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
    if (!draft.value || (ending.value ? !canEnd.value : !canSubmit.value))
      return;
    const {
      branchId: target,
      employeeId,
      existing,
      effectiveTo,
      ...schedule
    } = draft.value;
    const bulkEmployeeIds = bulk.value
      ? selectedEmployees.value.map((employee) => employee.id)
      : null;
    const path = attendancePath(
      `${root}${existing ? `/${existing.id}` : bulkEmployeeIds ? "/bulk" : ""}`,
      {
        branchId: target,
      },
    );
    const input = ending.value
      ? { action: "end", revision: existing?.revision }
      : {
          ...schedule,
          ...(bulkEmployeeIds
            ? { employeeIds: bulkEmployeeIds }
            : { employeeId }),
          effectiveTo: effectiveTo || null,
          revision: existing?.revision,
        };
    if (await save(path, existing ? "PATCH" : "POST", input)) {
      if (bulkEmployeeIds)
        toast.success(
          t("attendance.bulkShiftSaved", { count: bulkEmployeeIds.length }),
        );
      draft.value = null;
      if (branchId.value !== target) branchId.value = target;
      else await directory.load();
    }
  }
  return {
    options,
    branches,
    branchId,
    today,
    search,
    page,
    pageSize,
    rows,
    total,
    directory,
    draft,
    ending,
    bulk,
    selectedEmployees,
    employeeQuery,
    peoplePage,
    selectableBranches,
    shiftOptions,
    people,
    employeeOptions,
    canCreate,
    canEdit,
    canSubmit,
    canEnd,
    saving,
    saveError,
    open,
    openBulk,
    setBranch,
    pickEmployee,
    toggleBulkEmployee,
    close,
    submit,
  };
}
