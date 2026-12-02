import { computed, reactive, toRefs, watch } from "vue";
import { useAdminStore } from "../../../../stores/admin";
import type { SaleReportKind } from "../../../../../../../shared/saleReports";
import {
  defaultSaleSummaryPreferences,
  normalizeSaleSummaryPreferences,
} from "../services/saleSummaryPreferences";

export function useSaleSummaryPreferences(
  kind: SaleReportKind = "sale-summary",
) {
  const store = useAdminStore();
  const key = computed(() =>
    store.business.id && store.user.id
      ? `${kind}-view-v1:${store.business.id}:${store.user.id}`
      : "",
  );
  const preferences = reactive(defaultSaleSummaryPreferences(kind));
  let restoring = false;
  watch(
    key,
    (storageKey) => {
      let saved: unknown;
      try {
        saved = storageKey
          ? JSON.parse(localStorage.getItem(storageKey) || "null")
          : null;
      } catch {
        /* Invalid or unavailable storage uses the defaults. */
      }
      restoring = true;
      try {
        Object.assign(
          preferences,
          normalizeSaleSummaryPreferences(saved, kind),
        );
      } finally {
        restoring = false;
      }
    },
    { immediate: true, flush: "sync" },
  );
  watch(
    preferences,
    (value) => {
      if (restoring || !key.value) return;
      try {
        localStorage.setItem(key.value, JSON.stringify(value));
      } catch {
        /* Optional preferences must not interrupt the report. */
      }
    },
    { flush: "sync" },
  );
  return toRefs(preferences);
}
