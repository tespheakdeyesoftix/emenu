import { onScopeDispose, ref, watch, type Ref } from "vue";
import { SALE_FORM_DEBOUNCE_MS } from "../saleFormTiming";
import type { SaleDocumentDuplicates } from "../../../../../../shared/saleDocumentNumbers";

export function useSaleDocumentDuplicates(source: {
  number: Readonly<Ref<string>>;
  excludeId: Readonly<Ref<string>>;
  initial: Readonly<Ref<SaleDocumentDuplicates | null>>;
  request: (
    number: string,
    id: string,
    signal: AbortSignal,
  ) => Promise<SaleDocumentDuplicates>;
}) {
  const duplicateSales = ref<SaleDocumentDuplicates["duplicate_sales"]>([]),
    duplicateCount = ref(0);
  const duplicatesLoading = ref(false),
    duplicateError = ref("");
  let request: AbortController | undefined;
  let timer: ReturnType<typeof setTimeout> | undefined;
  function refreshDuplicates() {
    request?.abort();
    clearTimeout(timer);
    duplicateError.value = "";
    duplicatesLoading.value = false;
    duplicateSales.value = source.initial.value?.duplicate_sales ?? [];
    duplicateCount.value =
      source.initial.value?.duplicate_count ?? duplicateSales.value.length;
    const number = source.number.value.trim();
    if (!number) {
      duplicateSales.value = [];
      duplicateCount.value = 0;
      return;
    }
    duplicatesLoading.value = true;
    timer = setTimeout(async () => {
      const controller = new AbortController();
      request = controller;
      try {
        const result = await source.request(
          number,
          source.excludeId.value,
          controller.signal,
        );
        if (!controller.signal.aborted) {
          duplicateSales.value = result.duplicate_sales;
          duplicateCount.value = result.duplicate_count;
        }
      } catch (cause) {
        if (!controller.signal.aborted)
          duplicateError.value =
            cause instanceof Error ? cause.message : "Duplicate check failed";
      } finally {
        if (!controller.signal.aborted) duplicatesLoading.value = false;
      }
    }, SALE_FORM_DEBOUNCE_MS);
  }
  watch(
    () => [source.number.value, source.excludeId.value, source.initial.value],
    refreshDuplicates,
    { immediate: true, flush: "sync" },
  );
  onScopeDispose(() => {
    request?.abort();
    clearTimeout(timer);
  });
  return {
    duplicateSales,
    duplicateCount,
    duplicatesLoading,
    duplicateError,
    refreshDuplicates,
  };
}
