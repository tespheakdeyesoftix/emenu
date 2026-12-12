import {
  computed,
  onBeforeUnmount,
  onMounted,
  reactive,
  ref,
  toRefs,
  watch,
} from "vue";
import { useI18n } from "vue-i18n";
import type { DropdownOptions } from "frappe-ui";
import {
  employeeCommissionMetrics,
  employeeCommissionSummaryEndpoint,
  employeeCommissionSummaryOptionsEndpoint,
  type EmployeeCommissionMetric,
  type EmployeeCommissionReport,
  type EmployeeCommissionRow,
} from "../../../../../../../shared/employeeCommissionSummary";
import type { PayrollBranch } from "../../../../../../../shared/employeePayroll";
import type { SaleSummaryChartType } from "../../../../../../../shared/saleSummaryChart";
import { useAdminStore } from "../../../../stores/admin";
import { formatPosAmount, normalizeCurrency } from "../../../../utils/currency";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../../../utils/salesTable";
import { reportChartConfig } from "../../../reports/sale_reports/services/saleSummaryChartConfig";
import {
  employeeCommissionColors,
  employeeCommissionColumns,
  employeeCommissionPalette,
} from "../employeeCommissionPresentation";
import { useEmployeeCommissionOutput } from "./useEmployeeCommissionOutput";
import { payrollSummaryChartTypes } from "./usePayrollSummaryPreferences";
import { usePayrollSummaryFilters } from "./usePayrollSummaryFilters";

export function useEmployeeCommissionSummary() {
  const { t, locale } = useI18n();
  const store = useAdminStore();
  const filters = usePayrollSummaryFilters(
    () => void load(true),
    "employee-commission-filter-trigger",
  );
  const report = ref<EmployeeCommissionReport>();
  const loading = ref(false);
  const loadingOptions = ref(false);
  const error = ref("");
  const optionsError = ref("");
  let reportRequest: AbortController | undefined;
  let optionsRequest: AbortController | undefined;
  const busy = computed(() => loading.value || loadingOptions.value);
  const page = ref(1);
  const pageSize = ref(25);
  const sortBy = ref("commission_minor");
  const sortDir = ref<"asc" | "desc">("desc");
  const tableExpanded = ref(false);
  const kpiPickerOpen = ref(false);
  const columnPickerOpen = ref(false);
  const chartDataOpen = ref(false);

  const defaults = () => ({
    visibleKeys: employeeCommissionColumns.map(({ key }) => key),
    kpiKeys: [...employeeCommissionMetrics] as EmployeeCommissionMetric[],
    chartKeys: [
      "service_minor",
      "commission_minor",
    ] as EmployeeCommissionMetric[],
    chartType: "line" as SaleSummaryChartType,
    chartShowValues: false,
    showKpis: true,
    showChart: true,
  });
  const preferences = reactive(defaults());
  const {
    visibleKeys,
    kpiKeys,
    chartKeys,
    chartType,
    chartShowValues,
    showKpis,
    showChart,
  } = toRefs(preferences);
  const preferenceKey = computed(() =>
    store.business.id && store.user.id
      ? `employee-commission-view-v1:${store.business.id}:${store.user.id}`
      : "",
  );
  let restoring = false;
  watch(
    preferenceKey,
    (key) => {
      restoring = true;
      const fallback = defaults();
      try {
        const saved = key
          ? JSON.parse(localStorage.getItem(key) ?? "null")
          : null;
        const columns = fallback.visibleKeys.filter(
          (value) =>
            Array.isArray(saved?.visibleKeys) &&
            saved.visibleKeys.includes(value),
        );
        Object.assign(preferences, {
          visibleKeys: columns.length ? columns : fallback.visibleKeys,
          kpiKeys: Array.isArray(saved?.kpiKeys)
            ? employeeCommissionMetrics.filter((value) =>
                saved.kpiKeys.includes(value),
              )
            : fallback.kpiKeys,
          chartKeys: Array.isArray(saved?.chartKeys)
            ? employeeCommissionMetrics.filter((value) =>
                saved.chartKeys.includes(value),
              )
            : fallback.chartKeys,
          chartType:
            payrollSummaryChartTypes.find(
              (type) => type === saved?.chartType,
            ) ?? fallback.chartType,
          chartShowValues: saved?.chartShowValues === true,
          showKpis: saved?.showKpis !== false,
          showChart: saved?.showChart !== false,
        });
      } catch {
        Object.assign(preferences, fallback);
      } finally {
        restoring = false;
      }
    },
    { immediate: true, flush: "sync" },
  );
  watch(
    preferences,
    () => {
      if (restoring || !preferenceKey.value) return;
      try {
        localStorage.setItem(preferenceKey.value, JSON.stringify(preferences));
      } catch {
        /* Preferences still apply for the current session. */
      }
    },
    { flush: "sync" },
  );

  async function load(resetPage = false) {
    reportRequest?.abort();
    const controller = new AbortController();
    reportRequest = controller;
    loading.value = true;
    error.value = "";
    const { from, to, branchId } = filters.applied.value;
    try {
      const result: EmployeeCommissionReport = await store.request(
        `${employeeCommissionSummaryEndpoint}?${new URLSearchParams({ from, to, branchId })}`,
        { signal: controller.signal },
      );
      if (controller.signal.aborted) return;
      if (resetPage) page.value = 1;
      report.value = result;
      page.value = Math.min(
        page.value,
        Math.max(1, Math.ceil(result.rows.length / pageSize.value)),
      );
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("saleSummary.loadFailed");
    } finally {
      if (reportRequest === controller) loading.value = false;
    }
  }
  function syncBranch() {
    const branchId = filters.defaultBranch();
    filters.draft.branchId = branchId;
    filters.applied.value = { ...filters.applied.value, branchId };
  }
  async function loadOptions() {
    optionsRequest?.abort();
    const controller = new AbortController();
    optionsRequest = controller;
    loadingOptions.value = true;
    optionsError.value = "";
    try {
      const result: { branches: PayrollBranch[] } = await store.request(
        employeeCommissionSummaryOptionsEndpoint,
        { signal: controller.signal },
      );
      if (controller.signal.aborted) return;
      filters.branches.value = result.branches;
      syncBranch();
    } catch (cause) {
      if (!controller.signal.aborted)
        optionsError.value =
          cause instanceof Error ? cause.message : t("saleSummary.loadFailed");
    } finally {
      if (optionsRequest === controller) loadingOptions.value = false;
    }
    if (!controller.signal.aborted) void load(true);
  }
  onMounted(loadOptions);
  onBeforeUnmount(() => {
    optionsRequest?.abort();
    reportRequest?.abort();
  });
  watch(
    () => store.defaultBranchId,
    () => {
      if (loadingOptions.value) return;
      const previous = filters.applied.value.branchId;
      syncBranch();
      if (previous !== filters.applied.value.branchId) void load(true);
    },
  );
  watch([sortBy, sortDir, pageSize], () => {
    page.value = 1;
  });
  function sortColumn(key: string) {
    sortDir.value =
      sortBy.value === key && sortDir.value === "desc" ? "asc" : "desc";
    sortBy.value = key;
  }
  const collator = computed(
    () => new Intl.Collator(locale.value, { sensitivity: "base" }),
  );
  const rows = computed(() =>
    [...(report.value?.rows ?? [])].sort((left, right) => {
      const compared =
        sortBy.value === "label"
          ? collator.value.compare(left.label, right.label)
          : left[sortBy.value as EmployeeCommissionMetric] -
            right[sortBy.value as EmployeeCommissionMetric];
      return (
        (sortDir.value === "desc" ? -compared : compared) ||
        collator.value.compare(left.label, right.label) ||
        collator.value.compare(left.id, right.id)
      );
    }),
  );
  const table = computed(() => ({
    rows: rows.value.slice(
      (page.value - 1) * pageSize.value,
      page.value * pageSize.value,
    ),
    pagination: {
      total: rows.value.length,
      page: page.value,
      pages: Math.max(1, Math.ceil(rows.value.length / pageSize.value)),
    },
    sort: { by: sortBy.value, direction: sortDir.value },
  }));
  const columnLabel = (key: string) =>
    key === "label"
      ? t("employeeCommission.employee")
      : t("employeeCommission.metrics." + key);
  const columnOptions = computed(() =>
    employeeCommissionColumns.map(({ key }) => ({
      key,
      label: columnLabel(key),
    })),
  );
  const kpiOptions = computed(() =>
    employeeCommissionMetrics.map((key) => ({ key, label: columnLabel(key) })),
  );
  const visibleColumns = computed(() =>
    employeeCommissionColumns.filter(({ key }) =>
      visibleKeys.value.includes(key),
    ),
  );
  const sortOptions = computed(() =>
    columnOptions.value.map(({ key, label }) => ({ value: key, label })),
  );
  const totals = computed<EmployeeCommissionRow[]>(() =>
    report.value
      ? [
          {
            ...report.value.totals,
            id: "total",
            label: t("saleSummary.allResults"),
            code: "",
          },
        ]
      : [],
  );
  const toggle = <T extends string>(
    selection: T[],
    keys: T[],
    checked: boolean,
  ) =>
    checked
      ? [...new Set([...selection, ...keys])]
      : selection.filter((value) => !keys.includes(value));
  function toggleColumns(keys: string[], checked: boolean) {
    const next = toggle(visibleKeys.value, keys, checked);
    if (next.length) visibleKeys.value = next;
  }
  function toggleKpis(keys: string[], checked: boolean) {
    const next = toggle<EmployeeCommissionMetric>(
      kpiKeys.value,
      keys as EmployeeCommissionMetric[],
      checked,
    );
    if (next.length) kpiKeys.value = next;
  }
  const toggleChartMetric = (
    key: EmployeeCommissionMetric,
    checked: boolean,
  ) => {
    chartKeys.value = toggle(chartKeys.value, [key], checked);
  };
  const hideChartMetrics = (keys: string[]) => {
    chartKeys.value = chartKeys.value.filter((key) => !keys.includes(key));
  };
  const currency = computed(
    () => report.value?.currency ?? normalizeCurrency(store.business.currency),
  );
  const amount = (value: number) => formatPosAmount(value, currency.value);
  const number = (value: number) =>
    new Intl.NumberFormat(locale.value, { maximumFractionDigits: 2 }).format(
      value,
    );
  const metricValue = (key: EmployeeCommissionMetric, value: number) =>
    key.endsWith("_minor")
      ? amount(value)
      : key === "minutes"
        ? number(value / 60)
        : number(value);
  const cell = (row: EmployeeCommissionRow, key: string) =>
    key === "label"
      ? [row.label, row.code].filter(Boolean).join(" · ")
      : metricValue(
          key as EmployeeCommissionMetric,
          row[key as EmployeeCommissionMetric],
        );
  const metrics = computed(() =>
    report.value
      ? employeeCommissionMetrics
          .filter((key) => kpiKeys.value.includes(key))
          .map((key) => ({
            key,
            ...employeeCommissionPalette[key],
            label: columnLabel(key),
            value: metricValue(key, report.value!.totals[key]),
            description: "",
          }))
      : [],
  );
  const chartRows = computed(() =>
    (report.value?.chart ?? []).map(({ period, minutes, ...figures }) => ({
      ...figures,
      minutes: minutes / 60,
      label: formatBusinessDate(period),
      period: formatBusinessDate(period),
    })),
  );
  const chartTypeOptions = computed(() =>
    payrollSummaryChartTypes.map((value) => ({
      value,
      label: t("saleSummary.chartTypes." + value),
    })),
  );
  const chartMetrics = computed(() =>
    employeeCommissionMetrics.map((value) => ({
      value,
      label: columnLabel(value),
      color: employeeCommissionColors[value],
    })),
  );
  const chartConfig = computed(() =>
    reportChartConfig(
      chartKeys.value,
      columnLabel,
      employeeCommissionColors,
      amount,
      number,
      { money: currency.value, number: t("saleSummary.chartCount") },
    ),
  );
  const updatedAt = computed(() =>
    report.value
      ? formatSaleTimestamp(report.value.generatedAt, report.value.timezone)
      : "",
  );
  const output = useEmployeeCommissionOutput({
    report,
    rows,
    totals,
    branches: filters.branches,
    metrics,
    visibleKeys,
    columnLabel,
    cell,
    chartRows,
    chartKeys,
    chartType,
    chartShowValues,
    chartConfig,
  });
  const reportActions = computed<DropdownOptions>(() => [
    {
      label: t("saleSummary.exportExcel"),
      icon: "lucide-file-spreadsheet",
      onClick: output.exportExcel,
      disabled:
        !report.value || busy.value || !!error.value || output.exporting.value,
    },
    {
      label: t("saleSummary.showHideColumns"),
      icon: "lucide-columns-3",
      onClick: () => {
        columnPickerOpen.value = true;
      },
    },
    {
      label: t("employeeCommission.selectKpis"),
      icon: "lucide-layout-grid",
      onClick: () => {
        kpiPickerOpen.value = true;
      },
    },
    {
      label: t("saleSummary.showKpis"),
      icon: "lucide-panels-top-left",
      switch: true,
      switchValue: showKpis.value,
      onClick: (value: boolean) => {
        showKpis.value = value;
      },
    },
    {
      label: t("saleSummary.showChart"),
      icon: "lucide-chart-no-axes-combined",
      switch: true,
      switchValue: showChart.value,
      onClick: (value: boolean) => {
        showChart.value = value;
      },
    },
  ]);
  return {
    ...filters,
    ...output,
    report,
    reportActions,
    busy,
    error,
    optionsError,
    load,
    loadOptions,
    updatedAt,
    table,
    totals,
    cell,
    columnLabel,
    visibleColumns,
    sortOptions,
    sortBy,
    sortDir,
    sortColumn,
    page,
    pageSize,
    tableExpanded,
    visibleKeys,
    columnPickerOpen,
    columnOptions,
    toggleColumns,
    kpiPickerOpen,
    kpiKeys,
    kpiOptions,
    toggleKpis,
    showKpis,
    metrics,
    showChart,
    chartRows,
    chartKeys,
    chartMetrics,
    chartDataOpen,
    chartType,
    chartShowValues,
    chartTypeOptions,
    chartConfig,
    toggleChartMetric,
    hideChartMetrics,
    chartValue: (key: EmployeeCommissionMetric, value: number) =>
      key.endsWith("_minor") ? amount(value) : number(value),
  };
}
