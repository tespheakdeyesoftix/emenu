import { computed, onScopeDispose, ref, watch, type Ref } from "vue";
type ListNavigationSource<Row, Page> = {
  rows: Readonly<Ref<Row[]>>;
  page: Readonly<Ref<number>>;
  hasMore: Readonly<Ref<boolean>>;
  viewQuery: Readonly<Ref<string>>;
  loading: Readonly<Ref<boolean>>;
  requestPage: (query: URLSearchParams, signal: AbortSignal) => Promise<Page>;
  pageRows: (result: Page) => Row[];
  applyPage: (result: Page, query: URLSearchParams) => void;
  unavailableMessage: () => string;
};

export function useListRecordNavigation<
  Row extends { id: string },
  Page extends { page: number },
>(source: ListNavigationSource<Row, Page>) {
  const selectedId = ref("");
  const navigationLoading = ref(false);
  const navigationError = ref("");
  let request: AbortController | undefined;
  const selectedIndex = computed(() =>
    source.rows.value.findIndex((row) => row.id === selectedId.value),
  );
  const canPrevious = computed(
    () =>
      selectedIndex.value >= 0 &&
      !source.loading.value &&
      (selectedIndex.value > 0 || source.page.value > 1),
  );
  const canNext = computed(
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
  function open(id: string) {
    cancelNavigation();
    navigationError.value = "";
    selectedId.value = id;
  }
  function close() {
    cancelNavigation();
    navigationError.value = "";
    selectedId.value = "";
  }
  async function navigate(direction: -1 | 1) {
    if (
      navigationLoading.value ||
      source.loading.value ||
      selectedIndex.value < 0
    )
      return;
    if (direction === -1 ? !canPrevious.value : !canNext.value) return;
    navigationError.value = "";
    const adjacent = source.rows.value[selectedIndex.value + direction];
    if (adjacent) {
      selectedId.value = adjacent.id;
      return;
    }

    const currentId = selectedId.value;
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
        selectedId.value !== currentId ||
        source.viewQuery.value !== currentQuery
      )
        return;
      const rows = source.pageRows(result);
      const target = direction === 1 ? rows[0] : rows.at(-1);
      if (result.page !== targetPage || !target || target.id === currentId)
        throw new Error(source.unavailableMessage());
      source.applyPage(result, query);
      selectedId.value = target.id;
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
    selectedId,
    canPrevious,
    canNext,
    navigationLoading,
    navigationError,
    open,
    close,
    previous: () => navigate(-1),
    next: () => navigate(1),
  };
}
