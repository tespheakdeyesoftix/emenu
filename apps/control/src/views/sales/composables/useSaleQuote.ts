import { onScopeDispose, ref, watch, type Ref } from "vue";
import type { SaleFormQuote, SaleFormRecord } from "../saleForm";
import type { saleFormApi, SaleFormScope } from "../services/saleFormApi";
import { SALE_FORM_DEBOUNCE_MS } from "../saleFormTiming";

export function useSaleQuote(source: {
  api: ReturnType<typeof saleFormApi>;
  scope: Ref<SaleFormScope>;
  payload: Ref<Record<string, unknown>>;
  record: Ref<SaleFormRecord | null>;
  ready: Ref<boolean>;
  quote: Ref<SaleFormQuote | null>;
  failedMessage: () => string;
}) {
  const quoteLoading = ref(false),
    quoteError = ref("");
  let request: AbortController | undefined;
  let timer: ReturnType<typeof setTimeout> | undefined;
  function refreshQuote() {
    clearTimeout(timer);
    request?.abort();
    source.quote.value = null;
    quoteLoading.value = false;
    quoteError.value = "";
    if (!source.ready.value) return;
    quoteLoading.value = true;
    timer = setTimeout(async () => {
      const controller = new AbortController();
      request = controller;
      try {
        const result = await source.api.quote(
          source.scope.value,
          {
            ...source.payload.value,
            ...(source.record.value ? { sale_id: source.record.value.id } : {}),
          },
          controller.signal,
        );
        if (!controller.signal.aborted) source.quote.value = result;
      } catch (cause) {
        if (!controller.signal.aborted)
          quoteError.value =
            cause instanceof Error ? cause.message : source.failedMessage();
      } finally {
        if (!controller.signal.aborted) quoteLoading.value = false;
      }
    }, SALE_FORM_DEBOUNCE_MS);
  }
  watch(
    () => [
      JSON.stringify(source.payload.value),
      JSON.stringify(source.scope.value),
      source.ready.value,
    ],
    refreshQuote,
    { flush: "sync" },
  );
  onScopeDispose(() => {
    clearTimeout(timer);
    request?.abort();
  });
  return { quoteLoading, quoteError, refreshQuote };
}
