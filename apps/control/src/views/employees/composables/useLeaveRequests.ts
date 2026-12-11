import { computed, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import {
  leaveScopes,
  leaveStatuses,
  type LeaveOptions,
  type LeaveRequest,
  type LeaveScope,
} from "../../../../../../shared/employeeAttendance";
import type { EmployeeReference } from "../../../../../../shared/employees";
import {
  attendanceDate,
  attendancePath,
  useAttendanceQuery,
  useAttendanceSave,
} from "./useAttendance";

type LeaveDraft = {
  scope: LeaveScope;
  employeeId: string;
  branchId: string;
  shiftId: string;
  fromDate: string;
  toDate: string;
  leaveTypeId: string;
  reason: string;
};

export function useLeaveRequests() {
  const { t } = useI18n();
  const { status: requestedStatus, branchId: requestedBranch } =
    useRoute().query;
  const { store, saving, saveError, save } = useAttendanceSave();
  const {
    data: options,
    loading: optionsLoading,
    error: optionsError,
    load: loadOptions,
  } = useAttendanceQuery<LeaveOptions>(() => attendancePath("/leave/options"));
  const branches = computed(
    () => options.value?.branches.filter((branch) => branch.isActive) ?? [],
  );
  const activeBranches = computed(() =>
    branches.value.map((branch) => ({ label: branch.name, value: branch.id })),
  );
  const timezone = computed(() => options.value?.timezone ?? "UTC");
  const search = ref("");
  const status = ref<string>(
    leaveStatuses.find((value) => value === requestedStatus) ?? "",
  );
  const filterBranchId = ref(
    typeof requestedBranch === "string" ? requestedBranch : "",
  );
  const filterBranches = computed(() => options.value?.branches ?? []);
  const showBranchFilter = computed(() => filterBranches.value.length > 1);
  const filterBranchOptions = computed(() => [
    { value: "", label: t("employee.allBranches") },
    ...filterBranches.value.map((branch) => ({ value: branch.id, label: branch.name })),
  ]);
  const page = ref(1);
  const pageSize = 25;
  const statusOptions = computed(() => [
    { value: "", label: t("attendance.allStatuses") },
    ...leaveStatuses.map((value) => ({
      value,
      label: t(`attendance.${value}`),
    })),
  ]);
  watch([search, status, filterBranchId], () => { page.value = 1; }, { flush: "sync" });
  watch(options, (value) => {
    if (!value) return;
    if (value.branches.length === 1)
      filterBranchId.value = value.branches[0].id;
    else if (!value.branches.some((branch) => branch.id === filterBranchId.value))
      filterBranchId.value = "";
  });
  const { data, loading, error, load } = useAttendanceQuery<{
    requests: LeaveRequest[];
    total: number;
  }>(() =>
    options.value
      ? attendancePath("/leave", {
          q: search.value,
          status: status.value,
          branchId: filterBranchId.value,
          page: String(page.value),
          page_size: String(pageSize),
        })
      : "",
  );
  const draft = ref<LeaveDraft | null>(null);
  const detail = ref<LeaveRequest | null>(null);
  const decisionNote = ref("");
  const employeeQuery = ref("");
  const chosenEmployee = ref<EmployeeReference>();
  const {
    data: people,
    loading: peopleLoading,
    error: peopleError,
    load: loadPeople,
  } = useAttendanceQuery<{ employees: EmployeeReference[] }>(() => {
    const form = draft.value;
    if (!form || (form.scope === "shift" && !form.branchId)) return "";
    return attendancePath("/leave/people", {
      scope: form.scope,
      branchId: form.branchId,
      q: employeeQuery.value,
    });
  });
  const peopleOptions = computed(() => {
    const listed = [...(people.value?.employees ?? [])];
    if (
      chosenEmployee.value &&
      !listed.some((item) => item.id === chosenEmployee.value?.id)
    )
      listed.push(chosenEmployee.value);
    return listed.map((item) => ({
      label: `${item.name} · ${item.code}`,
      value: item.id,
    }));
  });
  const shiftOptions = computed(() => [
    { value: "", label: t("attendance.selectShift") },
    ...(
      branches.value.find((branch) => branch.id === draft.value?.branchId)
        ?.shifts ?? []
    )
      .filter((shift) => shift.isActive)
      .map((shift) => ({ value: shift.id, label: shift.name })),
  ]);
  const scopeOptions = computed(() =>
    leaveScopes.map((value) => ({ value, label: t(`attendance.${value}`) })),
  );
  const leaveTypes = computed(() => [
    { label: t("employee.unassigned"), value: "" },
    ...(options.value?.leaveTypes ?? [])
      .filter((item) => item.isActive)
      .map((item) => ({ value: item.id, label: item.name })),
  ]);
  const canSubmit = computed(
    () =>
      draft.value &&
      draft.value.employeeId &&
      draft.value.fromDate &&
      (draft.value.scope === "shift"
        ? draft.value.branchId && draft.value.shiftId
        : draft.value.toDate && draft.value.toDate >= draft.value.fromDate),
  );
  const canDecide = computed(
    () =>
      !store.isReadOnly &&
      (detail.value?.status === "pending" ||
        detail.value?.status === "approved"),
  );
  watch([() => draft.value?.scope, () => draft.value?.branchId], () => {
    if (draft.value) {
      draft.value.employeeId = "";
      draft.value.shiftId = "";
    }
    chosenEmployee.value = undefined;
    employeeQuery.value = "";
  });
  function pickEmployee(id: string) {
    if (!draft.value) return;
    chosenEmployee.value =
      people.value?.employees.find((item) => item.id === id) ??
      (chosenEmployee.value?.id === id ? chosenEmployee.value : undefined);
    draft.value.employeeId = chosenEmployee.value?.id ?? "";
  }
  function openNew() {
    saveError.value = "";
    const today = options.value?.today ?? "";
    draft.value = {
      scope: "full_day",
      employeeId: "",
      branchId: store.preferredBranchId(branches.value),
      shiftId: "",
      fromDate: today,
      toDate: today,
      leaveTypeId: "",
      reason: "",
    };
  }
  function openDetail(item: LeaveRequest) {
    saveError.value = "";
    decisionNote.value = "";
    detail.value = item;
  }
  function dateRange(item: LeaveRequest) {
    return item.fromDate === item.toDate
      ? attendanceDate(item.fromDate)
      : `${attendanceDate(item.fromDate)} – ${attendanceDate(item.toDate)}`;
  }
  const typeName = (id: string) =>
    options.value?.leaveTypes.find((item) => item.id === id)?.name ?? id;
  async function submit() {
    if (!draft.value || !canSubmit.value) return;
    const { scope, toDate, fromDate, ...input } = draft.value;
    if (
      await save(attendancePath("/leave"), "POST", {
        ...input,
        scope,
        fromDate,
        toDate: scope === "shift" ? fromDate : toDate,
      })
    ) {
      draft.value = null;
      status.value = "";
      page.value = 1;
      await load();
    }
  }
  async function decide(status: "approved" | "rejected" | "cancelled") {
    if (!detail.value || !canDecide.value) return;
    if (
      await save(attendancePath(`/leave/${detail.value.id}`), "PATCH", {
        status,
        revision: detail.value.revision,
        note: decisionNote.value,
      })
    ) {
      detail.value = null;
      await load();
    }
  }
  return {
    store,
    activeBranches,
    openNew,
    search,
    status,
    statusOptions,
    filterBranchId,
    filterBranchOptions,
    showBranchFilter,
    loading,
    optionsLoading,
    optionsError,
    error,
    loadOptions,
    load,
    data,
    dateRange,
    openDetail,
    page,
    pageSize,
    draft,
    saving,
    scopeOptions,
    peopleOptions,
    employeeQuery,
    peopleLoading,
    peopleError,
    loadPeople,
    pickEmployee,
    shiftOptions,
    leaveTypes,
    saveError,
    canSubmit,
    submit,
    detail,
    typeName,
    timezone,
    decisionNote,
    canDecide,
    decide,
  };
}
