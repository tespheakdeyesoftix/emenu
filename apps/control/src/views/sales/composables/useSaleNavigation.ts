import { computed, onScopeDispose, ref, watch, type Ref } from "vue";
import type { SaleRow, SalesPage } from "../../../utils/salesTable";

type SaleNavigationSource = {
  rows: Readonly<Ref<SaleRow[]>>;
  page: Readonly<Ref<number>>;
  hasMore: Readonly<Ref<boolean>>;
  viewQuery: Readonly<Ref<string>>;
  loading: Readonly<Ref<boolean>>;
  requestPage: (
    query: URLSearchParams,
    signal: AbortSignal,
  ) => Promise<SalesPage>;
  applyPage: (result: SalesPage, query: URLSearchParams) => void;
  unavailableMessage: () => string;
};

export function useSaleNavigation(source: SaleNavigationSource) {
  const selectedSaleId = ref("");
  const navigationLoading = ref(false);
  const navigationError = ref("");
  let request: AbortController | undefined;
  const selectedIndex = computed(() =>
    source.rows.value.findIndex((row) => row.id === selectedSaleId.value),
  );
  const canPreviousSale = computed(
    () =>
      selectedIndex.value >= 0 &&
      !source.loading.value &&
      (selectedIndex.value > 0 || source.page.value > 1),
  );
  const canNextSale = computed(
    () =>
      selectedIndex.value >= 0 &&
      !source.loading.value &&
      (selectedIndex.value < source.rows.value.length - 1 ||
        source.hasMore.value),
  );

  function cancelNavigation() {
    request?.abort();
    request = undefined;
    navigationLoading.value = false;
  }
  function openSaleDetail(id: string) {
    cancelNavigation();
    navigationError.value = "";
    selectedSaleId.value = id;
  }
  function closeSaleDetail() {
    cancelNavigation();
    navigationError.value = "";
    selectedSaleId.value = "";
  }
  async function navigateSale(direction: -1 | 1) {
    if (
      navigationLoading.value ||
      source.loading.value ||
      selectedIndex.value < 0
    )
      return;
    if (direction === -1 ? !canPreviousSale.value : !canNextSale.value) return;
    navigationError.value = "";
    const adjacent = source.rows.value[selectedIndex.value + direction];
    if (adjacent) {
      selectedSaleId.value = adjacent.id;
      return;
    }

    const currentId = selectedSaleId.value;
    const currentQuery = source.viewQuery.value;
    const targetPage = source.page.value + direction;
    const query = new URLSearchParams(currentQuery);
    query.set("page", String(targetPage));
    const controller = new AbortController();
    request = controller;
    navigationLoading.value = true;
    try {
      const result = await source.requestPage(query, controller.signal);
      if (
        controller.signal.aborted ||
        source.loading.value ||
        selectedSaleId.value !== currentId ||
        source.viewQuery.value !== currentQuery
      )
        return;
      const target = direction === 1 ? result.sales[0] : result.sales.at(-1);
      if (result.page !== targetPage || !target || target.id === currentId)
        throw new Error(source.unavailableMessage());
      source.applyPage(result, query);
      selectedSaleId.value = target.id;
    } catch (cause) {
      if (!controller.signal.aborted)
        navigationError.value =
          cause instanceof Error ? cause.message : source.unavailableMessage();
    } finally {
      if (request === controller) {
        request = undefined;
        navigationLoading.value = false;
      }
    }
  }
  watch(source.loading, (loading) => {
    if (loading) cancelNavigation();
  });
  onScopeDispose(cancelNavigation);
  return {
    selectedSaleId,
    canPreviousSale,
    canNextSale,
    navigationLoading,
    navigationError,
    openSaleDetail,
    closeSaleDetail,
    previousSale: () => navigateSale(-1),
    nextSale: () => navigateSale(1),
  };
}
