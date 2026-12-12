import { computed, onBeforeUnmount, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import {
  addBookingDays,
  bookingDateAt,
} from "../../../../../../shared/booking";
import type { AttendanceSummary } from "../../../../../../shared/employeeAttendance";
import {
  payrollOverviewEndpoint,
  type PayrollOverview,
} from "../../../../../../shared/employeePayroll";
import type {
  EmployeeOptions,
  EmployeeOverview,
  EmployeePage,
} from "../../../../../../shared/employees";
import { useAdminStore } from "../../../stores/admin";
import { attendancePath, useAttendanceQuery } from "./useAttendance";

export function useEmployeeOverview() {
  const { t, locale } = useI18n();
  const store = useAdminStore();
  const options = useAttendanceQuery<EmployeeOptions>(() =>
    attendancePath("/overview/options"),
  );
  const branches = computed(() => options.data.value?.branches ?? []);
  const requestedBranch = ref("");
  const branchId = computed({
    get: () => {
      if (branches.value.length === 1) return branches.value[0].id;
      return branches.value.some(
        (branch) => branch.id === requestedBranch.value,
      )
        ? requestedBranch.value
        : "";
    },
    set: (id: string) => {
      requestedBranch.value = id;
    },
  });
  const branchChoices = computed(() => [
    { value: "", label: t("employee.allBranches") },
    ...branches.value.map((branch) => ({
      value: branch.id,
      label: branch.name,
    })),
  ]);
  const selectedBranch = computed(() =>
    branches.value.find((branch) => branch.id === branchId.value),
  );
  const canViewDirectory = computed(() => store.canAccessPage("employees"));
  const canViewAttendance = computed(() =>
    store.canAccessPage("employeeAttendance"),
  );
  const canViewLeave = computed(() =>
    store.canAccessPage("employeeLeaveRequests"),
  );
  const canViewPayroll = computed(() => store.canAccessPage("employeePayroll"));
  const asOf = ref(Date.now());
  const today = computed(() =>
    bookingDateAt(asOf.value, store.business.timezone || "UTC"),
  );
  const firstJoinDate = computed(() => addBookingDays(today.value, -29));

  const workforce = useAttendanceQuery<EmployeeOverview>(() =>
    options.data.value
      ? attendancePath("/overview", { branchId: branchId.value })
      : "",
  );
  const payroll = useAttendanceQuery<PayrollOverview>(() =>
    canViewPayroll.value && options.data.value
      ? `${payrollOverviewEndpoint}?${new URLSearchParams({ branchId: branchId.value })}`
      : "",
  );
  function refreshVisiblePayroll() {
    if (document.visibilityState === "visible" && !payroll.loading.value)
      void payroll.load();
  }
  onMounted(() => {
    document.addEventListener("visibilitychange", refreshVisiblePayroll);
    window.addEventListener("focus", refreshVisiblePayroll);
  });
  onBeforeUnmount(() => {
    document.removeEventListener("visibilitychange", refreshVisiblePayroll);
    window.removeEventListener("focus", refreshVisiblePayroll);
  });
  const attendance = useAttendanceQuery<AttendanceSummary>(() =>
    canViewAttendance.value && options.data.value
      ? attendancePath("/attendance/summary", { branchId: branchId.value })
      : "",
  );
  const leave = useAttendanceQuery<{ total: number }>(() =>
    canViewLeave.value && options.data.value
      ? attendancePath("/leave", {
          branchId: branchId.value,
          status: "pending",
          countOnly: "1",
        })
      : "",
  );
  const joiners = useAttendanceQuery<EmployeePage>(() =>
    canViewDirectory.value && options.data.value
      ? attendancePath("", {
          branchId: branchId.value,
          joinFrom: firstJoinDate.value,
          joinTo: today.value,
          sort: "joinNewest",
          page_size: "4",
        })
      : "",
  );
  const showBranches = computed(
    () => branches.value.length > 1 && !branchId.value,
  );
  const compareRows = (
    a: { name: string; count: number },
    b: { name: string; count: number },
  ) => b.count - a.count || a.name.localeCompare(b.name, locale.value);
  const branchRows = computed(() => {
    const counts = new Map(
      workforce.data.value?.byBranch.map(({ id, count }) => [id, count]),
    );
    return branches.value
      .map(({ id, name }) => ({ id, name, count: counts.get(id) ?? 0 }))
      .sort(compareRows);
  });
  const departments = computed(
    () =>
      new Map(
        options.data.value?.settings.departments.map(({ id, name }) => [
          id,
          name,
        ]),
      ),
  );
  const departmentName = (id: string | null) =>
    (id && departments.value.get(id)) || t("employee.unassigned");
  const departmentRows = computed(() =>
    (workforce.data.value?.byDepartment ?? [])
      .map((row) => ({ ...row, name: departmentName(row.id) }))
      .sort(compareRows),
  );
  const activeRate = computed(() => {
    const counts = workforce.data.value?.counts;
    return counts?.total
      ? new Intl.NumberFormat(locale.value, { style: "percent" }).format(
          counts.active / counts.total,
        )
      : "";
  });
  const refreshing = computed(() =>
    [options, workforce, attendance, leave, joiners, payroll].some(
      (query) => query.loading.value,
    ),
  );

  async function refresh() {
    const previousDate = today.value;
    asOf.value = Date.now();
    if (!options.data.value) return options.load();
    await Promise.all([
      options.load(),
      workforce.load(),
      attendance.load(),
      leave.load(),
      payroll.load(),
      ...(today.value === previousDate ? [joiners.load()] : []),
    ]);
  }

  return {
    options,
    branches,
    branchId,
    branchChoices,
    selectedBranch,
    canViewDirectory,
    canViewAttendance,
    canViewLeave,
    canViewPayroll,
    today,
    workforce,
    attendance,
    leave,
    joiners,
    payroll,
    showBranches,
    branchRows,
    departmentRows,
    departmentName,
    activeRate,
    refreshing,
    refresh,
  };
}
