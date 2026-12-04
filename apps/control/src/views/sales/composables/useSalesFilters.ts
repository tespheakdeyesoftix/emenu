import { computed, onBeforeUnmount, onMounted, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute, useRouter } from "vue-router";
import type { DateRangeValue } from "frappe-ui";
import { useAdminStore } from "../../../stores/admin";
import { useDefaultBranchFilter } from "../../../composables/useDefaultBranchFilter";
import {
  salesFilterOrder,
  salesFilterPriority,
  salesFilterWidths,
  type FilterOptions,
  type SalesFilterChoices,
  type SalesFilterKey,
  type SalesFilterValues,
} from "../salesFilters";

import {
  pendingSaleStatuses,
  isPendingSaleStatus,
} from "../../../../../../shared/pendingSales";

export function useSalesFilters(pendingOnly = false) {
  const { t } = useI18n();
  const store = useAdminStore();
  const route = useRoute();
  const router = useRouter();
  const statuses = pendingOnly
    ? pendingSaleStatuses
    : (["open", "submitted", "bill_requested", "paid", "cancelled"] as const);
  let optionsRequest: AbortController | undefined;
  let searchTimer = 0;

  const search = ref("");
  const appliedSearch = ref("");
  const dateRange = ref<DateRangeValue>([]);
  const status = ref("");
  const createdSource = ref("");
  const customerId = ref("");
  const tableId = ref("");
  const branchId = useDefaultBranchFilter();
  const profileId = ref("");
  const saleType = ref("");
  const paymentTypeId = ref("");
  const sort = ref("newest");
  const sortDefinitions = [
    { value: "activity", column: "activity_at", direction: "desc" },
    { value: "newest", column: "created_at", direction: "desc" },
    { value: "oldest", column: "created_at", direction: "asc" },
    { value: "dateNewest", column: "business_date", direction: "desc" },
    { value: "dateOldest", column: "business_date", direction: "asc" },
    { value: "amountHigh", column: "total_minor", direction: "desc" },
    { value: "amountLow", column: "total_minor", direction: "asc" },
    { value: "customerAZ", column: "customer_name", direction: "asc" },
    { value: "referenceAZ", column: "document_number", direction: "asc" },
  ];
  const sortOptions = computed(() =>
    sortDefinitions.map((item) => ({
      value: item.value,
      label:
        item.value === "activity"
          ? t("salesDashboard.recent")
          : t("sales.sort." + item.value),
    })),
  );
  const statusOptions = computed(() => [
    {
      label: t(
        pendingOnly ? "sales.allPendingStatuses" : "pages.orders.allStatuses",
      ),
      value: "",
    },
    ...statuses.map((value) => ({
      value,
      label: t("selling.statuses." + value),
    })),
  ]);
  const options = ref<FilterOptions>({
    customers: [],
    tables: [],
    branches: [],
    profiles: [],
    sale_types: [],
    payment_types: [],
  });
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
  const saleTypeOptions = computed(() => [
    { value: "", label: t("salesDashboard.allSaleTypes") },
    ...options.value.sale_types.map((row) => ({
      value: row.id,
      label: row.name,
    })),
  ]);
  const paymentTypeOptions = computed(() => [
    { value: "", label: t("sales.allPaymentTypes") },
    ...options.value.payment_types.map((payment) => ({
      value: payment.id,
      label: payment.name + (payment.currency ? " · " + payment.currency : ""),
    })),
  ]);
  const optionsError = ref("");
  const optionsLoading = ref(false);
  const customerOptions = computed(() => [
    { value: "", label: t("sales.allCustomers") },
    ...options.value.customers.map((customer) => ({
      value: customer.id,
      label: customer.name,
    })),
  ]);
  const tableOptions = computed(() => [
    { value: "", label: t("pages.orders.allTables") },
    ...options.value.tables.map((table) => ({
      value: table.id,
      label:
        table.code && table.label && table.code !== table.label
          ? table.code + " · " + table.label
          : table.label || table.code || table.id,
      description: table.branch_name,
    })),
  ]);
  const filterValues = computed<SalesFilterValues>({
    get: () => ({
      dateRange: dateRange.value,
      status: status.value,
      createdSource: createdSource.value,
      customerId: customerId.value,
      tableId: tableId.value,
      branchId: branchId.value,
      profileId: profileId.value,
      saleType: saleType.value,
      paymentTypeId: paymentTypeId.value,
      sort: sort.value,
    }),
    set: (value) => {
      dateRange.value = value.dateRange;
      status.value = value.status;
      createdSource.value = value.createdSource;
      customerId.value = value.customerId;
      tableId.value = value.tableId;
      branchId.value = value.branchId;
      profileId.value = value.profileId;
      saleType.value = value.saleType;
      paymentTypeId.value = value.paymentTypeId;
      sort.value = value.sort;
    },
  });
  const filterChoices = computed<SalesFilterChoices>(() => ({
    status: statusOptions.value,
    createdSource: [
      { value: "", label: t("saleForm.allSources") },
      { value: "pos", label: t("saleForm.sources.pos") },
      { value: "admin", label: t("saleForm.sources.admin") },
    ],
    customerId: customerOptions.value,
    tableId: tableOptions.value,
    branchId: branchOptions.value,
    profileId: profileOptions.value,
    saleType: saleTypeOptions.value,
    paymentTypeId: paymentTypeOptions.value,
    sort: sortOptions.value,
  }));
  const filterRow = ref<HTMLElement | null>(null);
  const filterActions = ref<HTMLElement | null>(null);
  const filterRowWidth = ref(0);
  const filterActionsWidth = ref(0);
  let filterResizeObserver: ResizeObserver | undefined;
  const availableFilterKeys = computed(() => salesFilterOrder.filter(key => key !== 'branchId' || options.value.branches.length > 1));
  function measureFilterRow() {
    filterRowWidth.value = filterRow.value?.clientWidth ?? 0;
    filterActionsWidth.value =
      filterActions.value?.getBoundingClientRect().width ?? 0;
  }
  const inlineFilterKeys = computed(() => {
    // Reserve a usable search input and both action buttons. The measured action
    // width includes translations, badge counts and the compact screen layout.
    let remaining = filterRowWidth.value - filterActionsWidth.value - 176 - 10;
    const visible = new Set<SalesFilterKey>();
    for (const key of salesFilterPriority) {
      if (!availableFilterKeys.value.includes(key)) continue;
      const required = salesFilterWidths[key] + 10;
      if (required > remaining) break;
      visible.add(key);
      remaining -= required;
    }
    return availableFilterKeys.value.filter((key) => visible.has(key));
  });
  const overflowFilterKeys = computed(() =>
    availableFilterKeys.value.filter((key) => !inlineFilterKeys.value.includes(key)),
  );
  const activeOverflowCount = computed(
    () =>
      overflowFilterKeys.value.filter((key) => {
        const value = filterValues.value[key];
        return key === "sort"
          ? value !== "newest"
          : Array.isArray(value)
            ? value.length > 0
            : Boolean(value);
      }).length,
  );
  const advancedFiltersOpen = ref(false);
  const mobileFiltersQuery = window.matchMedia("(max-width: 767px)");
  const mobileAdvancedFilters = ref(mobileFiltersQuery.matches);
  function updateAdvancedFilterLayout(event: MediaQueryListEvent) {
    mobileAdvancedFilters.value = event.matches;
  }
  function restoreAdvancedFilterFocus() {
    if (!advancedFiltersOpen.value)
      document.getElementById("sales-advanced-filters-button")?.focus();
  }
  const advancedDraft = ref<SalesFilterValues>({
    ...filterValues.value,
    dateRange: [...dateRange.value] as DateRangeValue,
  });
  const advancedFilterKeys = computed(() =>
    overflowFilterKeys.value.length
      ? overflowFilterKeys.value
      : availableFilterKeys.value,
  );
  const advancedFilterChoices = computed<SalesFilterChoices>(() => ({
    ...filterChoices.value,
    profileId: [
      { value: "", label: t("salesDashboard.allRegisters") },
      ...options.value.profiles
        .filter(
          (profile) =>
            !advancedDraft.value.branchId ||
            profile.branch_id === advancedDraft.value.branchId,
        )
        .map((profile) => ({ value: profile.id, label: profile.name })),
    ],
  }));
  function openAdvancedFilters() {
    advancedDraft.value = {
      ...filterValues.value,
      dateRange: [...dateRange.value] as DateRangeValue,
    };
    advancedFiltersOpen.value = true;
  }
  function applyAdvancedFilters() {
    filterValues.value = {
      ...advancedDraft.value,
      dateRange: [...advancedDraft.value.dateRange] as DateRangeValue,
    };
    advancedFiltersOpen.value = false;
  }
  const hasFilters = computed(() =>
    Boolean(
      search.value.trim() ||
      dateRange.value.length ||
      status.value ||
      createdSource.value ||
      customerId.value ||
      tableId.value ||
      branchId.value ||
      profileId.value ||
      saleType.value ||
      paymentTypeId.value,
    ),
  );
  const searchPending = computed(
    () => search.value.trim() !== appliedSearch.value,
  );

  function clearFilters() {
    window.clearTimeout(searchTimer);
    search.value = "";
    appliedSearch.value = "";
    dateRange.value = [];
    status.value = "";
    createdSource.value = "";
    customerId.value = "";
    tableId.value = "";
    branchId.value = "";
    profileId.value = "";
    saleType.value = "";
    paymentTypeId.value = "";
  }
  function filterQuery() {
    const order =
      sortDefinitions.find((item) => item.value === sort.value) ||
      sortDefinitions[0];
    const query = new URLSearchParams({
      branch_id: branchId.value,
      sort_by: order.column,
      sort_direction: order.direction,
    });
    if (pendingOnly) query.set("scope", "pending");
    if (appliedSearch.value) query.set("query", appliedSearch.value);
    if (dateRange.value.length === 2) {
      query.set("business_date_from", dateRange.value[0]);
      query.set("business_date_to", dateRange.value[1]);
    }
    if (status.value) query.set("status", status.value);
    if (createdSource.value) query.set("created_source", createdSource.value);
    if (customerId.value) query.set("customer_id", customerId.value);
    if (tableId.value) query.set("table_id", tableId.value);
    if (branchId.value) query.set("branch_id", branchId.value);
    if (profileId.value) query.set("profile_id", profileId.value);
    if (saleType.value) query.set("sale_type", saleType.value);
    if (paymentTypeId.value) query.set("payment_type_id", paymentTypeId.value);
    return query;
  }
  function readRouteFilters() {
    const text = (key: string) =>
      typeof route.query[key] === "string" ? String(route.query[key]) : "";
    search.value = text("query");
    appliedSearch.value = text("query");
    const dates: DateRangeValue =
      text("business_date_from") && text("business_date_to")
        ? [text("business_date_from"), text("business_date_to")]
        : [];
    if (JSON.stringify(dates) !== JSON.stringify(dateRange.value))
      dateRange.value = dates;
    status.value =
      !pendingOnly || isPendingSaleStatus(text("status")) ? text("status") : "";
    customerId.value = text("customer_id");
    createdSource.value = ["pos", "admin"].includes(text("created_source"))
      ? text("created_source")
      : "";
    tableId.value = text("table_id");
    branchId.value = route.query.branch_id === undefined ? store.defaultBranchId : text("branch_id");
    profileId.value = text("profile_id");
    saleType.value = text("sale_type");
    paymentTypeId.value = text("payment_type_id");
    sort.value =
      sortDefinitions.find(
        (item) =>
          item.column === text("sort_by") &&
          item.direction === (text("sort_direction") || "desc"),
      )?.value || "newest";
  }
  readRouteFilters();

  async function loadOptions() {
    optionsRequest?.abort();
    const controller = new AbortController();
    optionsRequest = controller;
    optionsLoading.value = true;
    optionsError.value = "";
    try {
      const result = await store.request(
        "/api/admin/pos/sales/filter-options",
        { signal: controller.signal },
      );
      if (!controller.signal.aborted) options.value = result;
    } catch {
      if (!controller.signal.aborted)
        optionsError.value = t("sales.optionsFailed");
    } finally {
      if (!controller.signal.aborted) optionsLoading.value = false;
    }
  }

  watch(search, (value) => {
    window.clearTimeout(searchTimer);
    if (!value.trim()) {
      appliedSearch.value = "";
      return;
    }
    searchTimer = window.setTimeout(() => {
      appliedSearch.value = value.trim();
    }, 1000);
  });
  watch(() => route.fullPath, readRouteFilters);
  watch(() => store.defaultBranchId, (next, previous) => {
    if (!next || next === branchId.value || (route.query.branch_id !== undefined && branchId.value !== previous))
      return;
    branchId.value = next;
    tableId.value = "";
    profileId.value = "";
  });
  watch(
    [
      appliedSearch,
      dateRange,
      status,
      createdSource,
      customerId,
      tableId,
      branchId,
      profileId,
      saleType,
      paymentTypeId,
      sort,
    ],
    () => {
      const query = Object.fromEntries(filterQuery());
      if (pendingOnly && typeof route.query.sale === "string")
        query.sale = route.query.sale;
      if (JSON.stringify(query) !== JSON.stringify(route.query))
        void router.replace({ query });
    },
  );

  const queryString = computed(() => filterQuery().toString());

  onMounted(() => {
    mobileFiltersQuery.addEventListener("change", updateAdvancedFilterLayout);
    measureFilterRow();
    filterResizeObserver = new ResizeObserver(measureFilterRow);
    if (filterRow.value) filterResizeObserver.observe(filterRow.value);
    if (filterActions.value) filterResizeObserver.observe(filterActions.value);
    void loadOptions();
  });
  onBeforeUnmount(() => {
    mobileFiltersQuery.removeEventListener(
      "change",
      updateAdvancedFilterLayout,
    );
    filterResizeObserver?.disconnect();
    optionsRequest?.abort();
    window.clearTimeout(searchTimer);
  });

  return {
    search,
    searchPending,
    hasFilters,
    filterValues,
    filterChoices,
    filterQuery,
    queryString,
    filterRow,
    filterActions,
    inlineFilterKeys,
    activeOverflowCount,
    optionsError,
    optionsLoading,
    loadOptions,
    clearFilters,
    advancedFiltersOpen,
    mobileAdvancedFilters,
    advancedDraft,
    advancedFilterKeys,
    advancedFilterChoices,
    openAdvancedFilters,
    applyAdvancedFilters,
    restoreAdvancedFilterFocus,
  };
}
