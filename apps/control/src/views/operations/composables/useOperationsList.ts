import { computed, onBeforeUnmount, onMounted, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import type { DateRangeValue } from "frappe-ui";
import type {
  OperationKind,
  OperationOptions,
  OperationRecord,
  OperationsPage,
} from "../../../../../../shared/posOperations";
import { useAdminStore } from "../../../stores/admin";
import { useDefaultBranchFilter } from "../../../composables/useDefaultBranchFilter";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../../utils/salesTable";
import {
  fullSaleReference,
  saleReferenceLabel,
} from "../../../utils/saleReference";

export function useOperationsList(kind: OperationKind) {
  const { t } = useI18n();
  const store = useAdminStore();
  const isDay = kind === "working-days";
  const title = computed(() =>
    t(isDay ? "nav.workingDays" : "nav.cashierShifts"),
  );
  const search = ref("");
  const dateRange = ref<DateRangeValue>([]);
  const status = ref("");
  const branchId = useDefaultBranchFilter();
  const profileId = ref("");
  const records = ref<OperationRecord[]>([]);
  const options = ref<OperationOptions>({ branches: [], profiles: [] });
  const loading = ref(true);
  const optionsLoading = ref(false);
  const error = ref("");
  const optionsError = ref("");
  const page = ref(1);
  const total = ref(0);
  const hasMore = ref(false);
  const pageSize = 25;
  const selectedDayId = ref("");
  const selectedShiftId = ref("");
  let request: AbortController | undefined;
  let optionsRequest: AbortController | undefined;
  let timer: ReturnType<typeof setTimeout> | undefined;
  const branchOptions = computed(() => [
    { value: "", label: t("salesDashboard.allBranches") },
    ...options.value.branches.map((row) => ({
      value: row.id,
      label: row.name,
    })),
  ]);
  const profileOptions = computed(() => [
    { value: "", label: t("salesDashboard.allRegisters") },
    ...options.value.profiles
      .filter((row) => !branchId.value || row.branch_id === branchId.value)
      .map((row) => ({ value: row.id, label: row.name })),
  ]);
  const statusOptions = computed(() => [
    { value: "", label: t("pages.orders.allStatuses") },
    { value: "open", label: t("operations.open") },
    { value: "closed", label: t("operations.closed") },
  ]);
  const filterQuery = computed(() => {
    const query = new URLSearchParams();
    if (search.value.trim()) query.set("query", search.value.trim());
    if (status.value) query.set("status", status.value);
    if (branchId.value) query.set("branch_id", branchId.value);
    if (!isDay && profileId.value) query.set("profile_id", profileId.value);
    if (dateRange.value?.[0])
      query.set("business_date_from", dateRange.value[0]);
    if (dateRange.value?.[1]) query.set("business_date_to", dateRange.value[1]);
    return query.toString();
  });
  const hasFilters = computed(() => Boolean(filterQuery.value));
  const columns = computed(() => [
    { key: "id", label: t("operations.reference"), width: "140px" },
    { key: "business_date", label: t("selling.businessDate"), width: "110px" },
    {
      key: "location",
      label: t(isDay ? "sales.columns.branch" : "selling.profile"),
      width: "minmax(160px, 1fr)",
    },
    { key: "status", label: t("pages.orders.status"), width: "90px" },
    { key: "opened_at", label: t("operations.openedAt"), width: "165px" },
    { key: "opened_by_name", label: t("operations.openedBy"), width: "120px" },
    { key: "closed_at", label: t("operations.closedAt"), width: "165px" },
    {
      key: isDay ? "shift_count" : "variance_rows",
      label: t(isDay ? "operations.shifts" : "operations.discrepancies"),
      width: "115px",
    },
    {
      key: "report",
      label: t("operations.report.summaryReport"),
      width: "150px",
    },
  ]);
  function openDay(id: string) {
    selectedShiftId.value = "";
    selectedDayId.value = id;
  }
  function openShift(id: string) {
    selectedDayId.value = "";
    selectedShiftId.value = id;
  }
  const listOptions = {
    selectable: false,
    rowHeight: 64,
    getRowRoute: null,
    onRowClick: (row: OperationRecord) =>
      isDay ? openDay(row.id) : openShift(row.id),
  };
  function time(value: string | null, row: OperationRecord) {
    return (
      formatSaleTimestamp(value, row.timezone || store.business.timezone) || "—"
    );
  }
  async function load(nextPage = page.value) {
    clearTimeout(timer);
    request?.abort();
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    const query = new URLSearchParams(filterQuery.value);
    query.set("page", String(nextPage));
    query.set("page_size", String(pageSize));
    try {
      const result: OperationsPage = await store.request(
        "/api/admin/pos/" + kind + "?" + query,
        { signal: controller.signal },
      );
      if (controller.signal.aborted) return;
      records.value = result.records;
      page.value = result.page;
      total.value = result.total;
      hasMore.value = result.has_more;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("selling.loadFailed");
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  async function loadOptions() {
    optionsRequest?.abort();
    const controller = new AbortController();
    optionsRequest = controller;
    optionsLoading.value = true;
    optionsError.value = "";
    try {
      const result: OperationOptions = await store.request(
        "/api/admin/pos/" + kind + "/filter-options",
        { signal: controller.signal },
      );
      if (!controller.signal.aborted) options.value = result;
    } catch (cause) {
      if (!controller.signal.aborted)
        optionsError.value =
          cause instanceof Error ? cause.message : t("selling.loadFailed");
    } finally {
      if (!controller.signal.aborted) optionsLoading.value = false;
    }
  }
  function clearFilters() {
    search.value = "";
    dateRange.value = [];
    status.value = "";
    branchId.value = "";
    profileId.value = "";
  }
  watch(
    branchId,
    () => {
      profileId.value = "";
    },
    { flush: "sync" },
  );
  watch(filterQuery, () => {
    request?.abort();
    loading.value = true;
    clearTimeout(timer);
    timer = setTimeout(() => {
      void load(1);
    }, 250);
  });
  onMounted(() => {
    void load(1);
    void loadOptions();
  });
  onBeforeUnmount(() => {
    clearTimeout(timer);
    request?.abort();
    optionsRequest?.abort();
  });
  return {
    t,
    isDay,
    title,
    search,
    dateRange,
    status,
    branchId,
    profileId,
    records,
    loading,
    error,
    optionsLoading,
    optionsError,
    page,
    total,
    hasMore,
    pageSize,
    hasFilters,
    branchOptions,
    profileOptions,
    statusOptions,
    columns,
    listOptions,
    selectedDayId,
    selectedShiftId,
    openDay,
    openShift,
    time,
    reference: saleReferenceLabel,
    fullReference: fullSaleReference,
    formatBusinessDate,
    load,
    loadOptions,
    clearFilters,
  };
}
