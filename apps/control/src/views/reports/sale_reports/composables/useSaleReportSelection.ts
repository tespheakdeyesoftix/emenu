import { computed, reactive, toRefs, watch, type Ref } from "vue";
import type { SaleReportKind } from "../../../../../../../shared/saleReports";
import {
  defaultSaleReportSelection,
  normalizeSaleReportSelection,
} from "../services/saleSummaryPreferences";

// Keep the last selection separate from display preferences, whose key changes by view.
export function useSaleReportSelection(
  kind: SaleReportKind,
  identity: Ref<{ businessId: string; userId: string }>,
  storage?: Pick<Storage, "getItem" | "setItem">,
) {
  const key = computed(() =>
    identity.value.businessId && identity.value.userId
      ? `${kind}-selection-v1:${identity.value.businessId}:${identity.value.userId}`
      : "",
  );
  const selection = reactive(defaultSaleReportSelection(kind));
  let restoring = false;
  watch(
    key,
    (storageKey) => {
      let saved: unknown;
      try {
        saved = storageKey
          ? JSON.parse((storage ?? localStorage).getItem(storageKey) || "null")
          : null;
      } catch {
        /* Missing, corrupt or unavailable storage uses report defaults. */
      }
      restoring = true;
      try {
        Object.assign(selection, normalizeSaleReportSelection(saved, kind));
      } finally {
        restoring = false;
      }
    },
    { immediate: true, flush: "sync" },
  );
  watch(
    selection,
    (value) => {
      if (restoring || !key.value) return;
      try {
        (storage ?? localStorage).setItem(
          key.value,
          JSON.stringify(normalizeSaleReportSelection(value, kind)),
        );
      } catch {
        /* Storage is optional; the report still works for this session. */
      }
    },
    { flush: "sync" },
  );
  return toRefs(selection);
}
