import { computed, ref, watch, type Ref } from "vue";
import type { SaleFormDraft } from "../saleForm";

export function useSaleItemsPaging(
  draft: Ref<SaleFormDraft>,
  addLine: () => void,
) {
  const itemPage = ref(1),
    itemPageSize = ref(20);
  const itemPageSizeOptions = [20, 50, 100].map((value) => ({
    value: String(value),
    label: String(value),
  }));
  const itemPages = computed(() =>
    Math.max(1, Math.ceil(draft.value.lines.length / itemPageSize.value)),
  );
  const itemOffset = computed(() => (itemPage.value - 1) * itemPageSize.value);
  const pagedItems = computed(() =>
    draft.value.lines
      .slice(itemOffset.value, itemOffset.value + itemPageSize.value)
      .map((line, index) => ({ line, index: itemOffset.value + index })),
  );
  function setItemPage(page: number) {
    itemPage.value = Math.max(1, Math.min(itemPages.value, page));
  }
  function setItemPageSize(value: string) {
    const size = Number(value);
    if (![20, 50, 100].includes(size)) return;
    const offset = itemOffset.value;
    itemPageSize.value = size;
    setItemPage(Math.floor(offset / size) + 1);
  }
  function addPagedItem() {
    const length = draft.value.lines.length;
    addLine();
    if (draft.value.lines.length > length) setItemPage(itemPages.value);
  }
  watch(
    () => draft.value.lines.length,
    () => setItemPage(itemPage.value),
    { flush: "sync" },
  );
  return {
    itemPage,
    itemPageSize,
    itemPageSizeOptions,
    itemPages,
    itemOffset,
    pagedItems,
    setItemPage,
    setItemPageSize,
    addPagedItem,
  };
}
