import { computed, inject, ref } from "vue";
import {
  defaultEmployeeCommissionDetailSort,
  employeeCommissionDetailsEndpoint,
  type EmployeeCommissionDetailColumn,
  type EmployeeCommissionDetails,
  type EmployeeCommissionDetailSort,
  type EmployeeCommissionFilters,
  type EmployeeCommissionRate,
} from "../../../../../../../shared/employeeCommissionSummary";
import { workspaceShellKey } from "../../../../composables/workspaceShellContext";
import { isMobileWorkspace } from "../../../../utils/mobileWorkspace";
import { useAttendanceQuery } from "../../composables/useAttendance";

export type CommissionDetailView = "cards" | "table";
export type CommissionDetailRate = "all" | EmployeeCommissionRate;

export const commissionDetailColumnLabel: Record<
  EmployeeCommissionDetailColumn,
  string
> = {
  service: "employeeCommission.detail.service",
  createdAt: "employeeCommission.detail.created",
  rate: "employeeCommission.detail.type",
  portion: "employeeCommission.detail.portion",
  minutes: "employeeCommission.detail.duration",
  serviceMinor: "employeeCommission.metrics.service_minor",
  commissionMinor: "employeeCommission.detail.commission",
  included: "employeeCommission.detail.payroll",
};

export function useEmployeeCommissionDetails(
  employeeId: string,
  filters: EmployeeCommissionFilters,
) {
  const workspace = inject(workspaceShellKey, null);
  const viewChoice = ref<CommissionDetailView>();
  const view = computed(
    () =>
      viewChoice.value ??
      ((workspace?.isMobile.value ?? isMobileWorkspace()) ? "cards" : "table"),
  );
  const rate = ref<CommissionDetailRate>("all");
  const page = ref(1);
  const sort = ref({ ...defaultEmployeeCommissionDetailSort });
  const result = useAttendanceQuery<EmployeeCommissionDetails>(
    () =>
      `${employeeCommissionDetailsEndpoint}?${new URLSearchParams({
        ...filters,
        employeeId,
        rate: rate.value,
        page: String(page.value),
        sortBy: sort.value.by,
        sortDir: sort.value.direction,
      })}`,
    { keepPreviousData: true },
  );
  function selectRate(value: CommissionDetailRate) {
    if (rate.value === value) return;
    page.value = 1;
    rate.value = value;
  }
  function setSort(
    by: EmployeeCommissionDetailColumn,
    direction: EmployeeCommissionDetailSort["direction"],
  ) {
    if (by === sort.value.by && direction === sort.value.direction) return;
    sort.value = { by, direction };
    page.value = 1;
  }
  const sortBy = computed({
    get: () => sort.value.by,
    set: (by) => setSort(by, "asc"),
  });
  const sortDirection = computed({
    get: () => sort.value.direction,
    set: (direction) => setSort(sort.value.by, direction),
  });
  function sortColumn(by: EmployeeCommissionDetailColumn) {
    setSort(
      by,
      by === sort.value.by && sort.value.direction === "asc" ? "desc" : "asc",
    );
  }
  return {
    ...result,
    view,
    viewChoice,
    rate,
    page,
    selectRate,
    sort,
    sortBy,
    sortDirection,
    sortColumn,
  };
}
