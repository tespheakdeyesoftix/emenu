import { computed, reactive, toRefs, watch } from "vue";
import {
  payrollSummaryGroups,
  payrollSummaryMetrics,
  payrollSummarySortKeys,
  type PayrollSummaryGroup,
  type PayrollSummaryMetric,
} from "../../../../../../../shared/payrollSummaryReport";
import type { SaleSummaryChartType } from "../../../../../../../shared/saleSummaryChart";
import { useAdminStore } from "../../../../stores/admin";
import {
  isPayrollSummaryAttendanceColumn,
  isPayrollSummaryComponentColumn,
} from "../payrollSummaryPresentation";

export const payrollSummaryChartTypes = ["line", "bar", "area"] as const;

export function usePayrollSummaryPreferences() {
  const store = useAdminStore();
  const defaults = () => ({
    group: "period" as PayrollSummaryGroup,
    visibleKeys: [...payrollSummarySortKeys] as string[],
    showKpis: true,
    showChart: true,
    chartType: "line" as SaleSummaryChartType,
    chartShowValues: false,
    chartMetrics: ["net_minor"] as PayrollSummaryMetric[],
  });
  const state = reactive(defaults());
  const key = computed(() =>
    store.business.id && store.user.id
      ? `payroll-summary-view-v1:${store.business.id}:${store.user.id}`
      : "",
  );
  let restoring = false;
  watch(
    key,
    (storageKey) => {
      restoring = true;
      try {
        const fallback = defaults();
        const saved = storageKey
          ? JSON.parse(localStorage.getItem(storageKey) || "null")
          : null;
        if (!saved || typeof saved !== "object") {
          Object.assign(state, fallback);
          return;
        }
        const visible = Array.isArray(saved.visibleKeys)
          ? [
              ...new Set<string>(
                saved.visibleKeys.filter(
                  (value: unknown): value is string =>
                    typeof value === "string" &&
                    (fallback.visibleKeys.includes(value) ||
                      isPayrollSummaryAttendanceColumn(value) ||
                      isPayrollSummaryComponentColumn(value)),
                ),
              ),
            ]
          : [];
        Object.assign(state, {
          group:
            payrollSummaryGroups.find((value) => value === saved.group) ||
            fallback.group,
          visibleKeys: visible.length ? visible : fallback.visibleKeys,
          showKpis:
            typeof saved.showKpis === "boolean"
              ? saved.showKpis
              : fallback.showKpis,
          showChart:
            typeof saved.showChart === "boolean"
              ? saved.showChart
              : fallback.showChart,
          chartType:
            payrollSummaryChartTypes.find(
              (value) => value === saved.chartType,
            ) || fallback.chartType,
          chartShowValues:
            typeof saved.chartShowValues === "boolean"
              ? saved.chartShowValues
              : fallback.chartShowValues,
          chartMetrics: Array.isArray(saved.chartMetrics)
            ? payrollSummaryMetrics.filter((value) =>
                saved.chartMetrics.includes(value),
              )
            : fallback.chartMetrics,
        });
      } catch {
        Object.assign(state, defaults());
      } finally {
        restoring = false;
      }
    },
    { immediate: true, flush: "sync" },
  );
  watch(
    state,
    () => {
      if (restoring || !key.value) return;
      try {
        localStorage.setItem(key.value, JSON.stringify(state));
      } catch {
        /* The current view still works when storage is unavailable. */
      }
    },
    { flush: "sync" },
  );
  return toRefs(state);
}
