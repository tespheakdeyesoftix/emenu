import { computed, inject, onBeforeUnmount, onMounted, ref, watch } from "vue";
import { useWorkspacePageActions } from "../../../composables/useWorkspacePageActions";
import { workspaceShellKey } from "../../../composables/workspaceShellContext";
import { useI18n } from "vue-i18n";
import { useRoute, useRouter } from "vue-router";
import { useAdminStore } from "../../../stores/admin";
import type { SaleRow, SalesPage } from "../../../utils/salesTable";
import { useSalesFilters } from "./useSalesFilters";
import { useSalesColumns } from "./useSalesColumns";
import { useSalesExport } from "./useSalesExport";
import { useSaleNavigation } from "./useSaleNavigation";

export function useSalesList(pendingOnly = false) {
  const { t } = useI18n();
  const store = useAdminStore();
  const workspaceHome = inject(workspaceShellKey)?.home;
  const route = useRoute();
  const router = useRouter();
  const filters = useSalesFilters(pendingOnly);
  const columns = useSalesColumns();
  const sales = ref<SaleRow[]>([]);
  const pageSize = 25;
  const page = ref(1);
  const total = ref(0);
  const hasMore = ref(false);
  const loading = ref(true);
  const error = ref("");
  const viewQuery = ref("");
  const saleFormOpen = ref(false);
  const editingSaleId = ref("");
  const startWithPayment = ref(false);
  let listRequest: AbortController | undefined;

  const filterQuery = filters.filterQuery;

  function applyPage(result: SalesPage, query: URLSearchParams) {
    sales.value = result.sales;
    page.value = result.page;
    total.value = result.total;
    hasMore.value = result.has_more;
    viewQuery.value = query.toString();
  }
  const navigation = useSaleNavigation({
    rows: sales,
    page,
    hasMore,
    viewQuery,
    loading,
    requestPage: (query, signal) =>
      store.request("/api/admin/pos/sales?" + query, { signal }),
    applyPage,
    unavailableMessage: () => t("saleDetail.navigationUnavailable"),
  });
  const requestedSaleId = computed(() =>
    pendingOnly && route.name === "pendingSales" && typeof route.query.sale === "string" &&
    /^[a-zA-Z0-9_-]{1,80}$/.test(route.query.sale)
      ? route.query.sale : "",
  );
  watch(requestedSaleId, (id, previousId) => {
    if (id) navigation.openSaleDetail(id);
    else if (previousId && navigation.selectedSaleId.value === previousId)
      navigation.closeSaleDetail();
  }, { immediate: true });

  function closeSaleDetail() {
    navigation.closeSaleDetail();
    if (requestedSaleId.value) {
      const query = { ...route.query };
      delete query.sale;
      void router.replace({ query });
    }
  }

  const saleListOptions = {
    ...columns.saleListOptions,
    getRowRoute: null,
    onRowClick: (row: SaleRow) => navigation.openSaleDetail(row.id),
  };

  async function load(nextPage: number) {
    listRequest?.abort();
    const controller = new AbortController();
    listRequest = controller;
    const query = filterQuery();
    query.set("page", String(nextPage));
    query.set("page_size", String(pageSize));
    loading.value = true;
    error.value = "";
    try {
      const result: SalesPage = await store.request(
        "/api/admin/pos/sales?" + query,
        { signal: controller.signal },
      );
      if (controller.signal.aborted) return;
      applyPage(result, query);
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("selling.loadFailed");
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }

  const exporter = useSalesExport({
    sales,
    total,
    page,
    loading,
    error,
    viewQuery,
    searchPending: filters.searchPending,
    visibleColumns: columns.visibleColumns,
  });

  const pageActions = computed(() => [
    {
      label: t("sales.showHideColumns"),
      icon: "lucide-columns-3",
      onClick: () => {
        columns.columnsOpen.value = true;
      },
    },
    {
      label: t("sales.exportTitle"),
      icon: "lucide-download",
      disabled:
        loading.value ||
        filters.searchPending.value ||
        Boolean(error.value) ||
        !sales.value.length,
      onClick: exporter.openExport,
    },
  ]);

  function openNewSale() {
    editingSaleId.value = "";
    startWithPayment.value = false;
    saleFormOpen.value = true;
  }
  useWorkspacePageActions("salesList", {
    "new-sale": openNewSale,
    "sale-columns": () => { columns.columnsOpen.value = true; },
    "export-sales": () => {
      if (filters.searchPending.value || error.value || !sales.value.length) return false;
      exporter.openExport();
    },
  }, () => !loading.value);
  function editSale(id: string, withPayment = false) {
    closeSaleDetail();
    editingSaleId.value = id;
    startWithPayment.value = withPayment;
    saleFormOpen.value = true;
  }
  function closeSaleForm() {
    saleFormOpen.value = false;
    editingSaleId.value = "";
    startWithPayment.value = false;
  }
  async function refresh() {
    await Promise.all([load(page.value), filters.loadOptions()]);
  }
  async function saleSaved() {
    workspaceHome?.retry();
    await refresh();
    if (pendingOnly && !loading.value && !error.value && !sales.value.length && page.value > 1)
      await load(page.value - 1);
  }

  watch(filters.queryString, () => {
    void load(1);
  });
  onMounted(() => {
    void load(1);
  });
  onBeforeUnmount(() => {
    listRequest?.abort();
  });

  return {
    ...filters,
    ...columns,
    ...exporter,
    ...navigation,
    closeSaleDetail,
    saleListOptions,
    sales,
    pageSize,
    page,
    total,
    hasMore,
    loading,
    error,
    load,
    refresh,
    pageActions,
    saleFormOpen,
    editingSaleId,
    startWithPayment,
    openNewSale,
    editSale,
    closeSaleForm,
    saleSaved,
  };
}
