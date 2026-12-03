import { computed, ref, watch, type Ref } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../../stores/admin";
import type { OperationReportType } from "../../../../../../shared/posOperations";
import {
  defaultOperationSummaryVisibility,
  normalizeOperationSummaryVisibility,
  operationSummaryPreferencesKey,
  operationSummarySectionKeys,
  type OperationSummarySection,
} from "../services/operationSummaryPreferences";
export function useOperationSummarySections(
  reportType: Ref<OperationReportType>,
) {
  const store = useAdminStore(),
    { t } = useI18n(),
    visibility = ref(defaultOperationSummaryVisibility());
  const storageKey = computed(() =>
    operationSummaryPreferencesKey(store.business.id, store.user.id),
  );
  const labels = {
    header: "headerSection",
    metadata: "metadataSection",
    summary: "saleBreakdown",
    revenue: "revenueGroups",
    payments: "paymentBreakdown",
    transactions: "transactions",
    voids: "voidBills",
  };
  const options = computed(() =>
    reportType.value === "sales"
      ? operationSummarySectionKeys.map((key) => ({
          key,
          label: t("operations.report." + labels[key]),
          visible: visibility.value[key],
          disabled:
            !["header", "metadata"].includes(key) &&
            visibility.value[key] &&
            operationSummarySectionKeys.filter(
              (k) => !["header", "metadata"].includes(k) && visibility.value[k],
            ).length === 1,
        }))
      : [],
  );
  function restore() {
    let saved: unknown;
    try {
      saved = storageKey.value
        ? JSON.parse(localStorage.getItem(storageKey.value) || "null")
        : null;
    } catch {}
    visibility.value = normalizeOperationSummaryVisibility(saved);
  }
  watch(storageKey, restore, { immediate: true, flush: "sync" });
  function toggle(key: OperationSummarySection, value: boolean) {
    const option = options.value.find((o) => o.key === key);
    if (!option || (option.disabled && !value)) return;
    visibility.value = { ...visibility.value, [key]: value };
    if (storageKey.value)
      try {
        localStorage.setItem(
          storageKey.value,
          JSON.stringify(visibility.value),
        );
      } catch {}
  }
  return {
    sectionVisibility: visibility,
    sectionOptions: options,
    toggleSection: toggle,
    restoreSections: restore,
  };
}
