import { useSaleReportFilters } from "./useSaleReportFilters";
import {
  saleReportDefinitions,
  saleReportChartMetrics,
  saleReportMetricKeys,
  saleReportColumns,
  topSaleViews,
  voidSaleViews,
  topSaleLimits,
  type SaleReportKind,
} from "../../../../../../../shared/saleReports";
import {
  reportText,
  reportColumnLabel,
  reportCell,
  reportChart,
} from "../services/saleReportPresentation";
import type {
  SaleReport as SaleSummaryReport,
  SaleReportRow as SaleSummaryRow,
  SaleReportQuery as SaleSummaryQuery,
} from "../../../../../../../shared/saleReports";
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from "vue";
import { useI18n } from "vue-i18n";
import type { DropdownOptions } from "frappe-ui";
import { useAdminStore } from "../../../../stores/admin";
import { formatPosAmount } from "../../../../utils/currency";
import { saleSummaryApi } from "../services/saleSummaryApi";
import { useSaleSummaryPrint } from "./useSaleSummaryPrint";
import { useSaleSummaryExport } from "./useSaleSummaryExport";
import { useSaleSummaryPreferences } from "./useSaleSummaryPreferences";
import { useSaleReportSelection } from "./useSaleReportSelection";
import {
  saleSummaryChartConfig,
  saleSummaryChartColors,
} from "../services/saleSummaryChartConfig";
import {
  saleSummaryChartMetrics,
  type SaleSummaryChartMetric,
} from "../../../../../../../shared/saleSummaryChart";

export function useSaleSummaryReport(kind: SaleReportKind = "sale-summary") {
  const definition = saleReportDefinitions[kind];
  const { t, locale } = useI18n();
  const store = useAdminStore();
  const { groupBy, view, topLimit } = useSaleReportSelection(
    kind,
    computed(() => ({ businessId: store.business.id, userId: store.user.id })),
  );
  const {
    showKpis,
    showChart,
    chartType,
    chartShowValues,
    chartMetrics,
    visibleColumns: columnSelection,
  } = useSaleSummaryPreferences(
    kind,
    computed(() => ({ group: groupBy.value, view: view.value })),
  );
  const api = saleSummaryApi(store.request, kind);
  const {
    draft,
    applied,
    options,
    choices,
    dirty,
    dateScope,
    hasTables,
    hasTableGroups,
    basicSelectFields,
    advancedSelectFields,
    advancedCount,
    mobileFilters,
    filterSheetOpen,
    restoreFilterFocus,
    openAdvancedSearch,
    restoreAdvancedFocus,
    advancedOpen,
    validation,
    optionsError,
    loadOptions,
    apply,
    reset,
    preset,
  } = useSaleReportFilters(
    api.options,
    () => void load(),
    () => {
      if (!groupOptions.value.some((option) => option.value === groupBy.value))
        groupBy.value = definition.group;
    },
    () => report.value?.meta.filters,
  );
  watch(
    chartMetrics,
    (keys) => {
      const valid = keys.filter((key) =>
        saleReportChartMetrics(kind, view.value).includes(key),
      );
      if (valid.length !== keys.length) chartMetrics.value = valid;
    },
    { immediate: true },
  );
  const viewOptions = computed(() =>
    (kind === "top-sale"
      ? topSaleViews
      : kind === "void-sale"
        ? voidSaleViews
        : []
    ).map((value) => ({ value, label: t("saleReports.views." + value) })),
  );
  const topLimitOptions = computed(() =>
    topSaleLimits.map((value) => ({
      value,
      label: t(
        view.value === "low" ? "saleReports.lowLimit" : "saleReports.topLimit",
        { count: value },
      ),
    })),
  );
  const groupChangePending = ref(false);
  let groupChangeTimer: ReturnType<typeof setTimeout> | undefined;
  function cancelGroupChange() {
    clearTimeout(groupChangeTimer);
    groupChangeTimer = undefined;
    groupChangePending.value = false;
  }
  const sortBy = ref<string>(
      kind === "top-sale" && view.value === "no_sales"
        ? "label"
        : definition.sort,
    ),
    sortDir = ref<"asc" | "desc">(
      kind === "hourly-sale-summary" ||
        (kind === "top-sale" && view.value !== "top")
        ? "asc"
        : "desc",
    );
  const pageSize = ref(25),
    chartDataOpen = ref(false);
  const tableExpanded = ref(false);
  const selectedSaleId = ref("");
  let saleDetailTrigger: HTMLElement | undefined;
  function openSaleDetail(id: string) {
    if (kind !== "sale-transaction" || !id) return;
    if (!selectedSaleId.value && document.activeElement instanceof HTMLElement)
      saleDetailTrigger = document.activeElement;
    selectedSaleId.value = id;
  }
  async function closeSaleDetail() {
    selectedSaleId.value = "";
    await nextTick();
    if (saleDetailTrigger?.isConnected) saleDetailTrigger.focus();
    saleDetailTrigger = undefined;
  }
  const chartMetricOptions = computed(() =>
    saleReportChartMetrics(kind, view.value).map((value) => ({
      value,
      label: columnLabel(value),
      color: saleSummaryChartColors[value],
    })),
  );
  function toggleChartMetric(key: SaleSummaryChartMetric, visible: boolean) {
    chartMetrics.value = saleSummaryChartMetrics.filter((metric) =>
      metric === key ? visible : chartMetrics.value.includes(metric),
    );
  }
  function hideChartMetrics(keys: string[]) {
    chartMetrics.value = chartMetrics.value.filter(
      (key) => !keys.includes(key),
    );
  }
  const chartTypeOptions = computed(() =>
    (["line", "bar", "area"] as const).map((value) => ({
      value,
      label: t("saleSummary.chartTypes." + value),
    })),
  );
  async function closeExpandedTable() {
    tableExpanded.value = false;
    await nextTick();
    document.getElementById("sale-summary-expand-trigger")?.focus();
  }
  function restoreChartFocus() {
    if (chartDataOpen.value) return;
    document.getElementById("sale-summary-chart-data-trigger")?.focus();
  }
  const report = ref<SaleSummaryReport>(),
    loading = ref(false),
    error = ref("");
  let request: AbortController | undefined;
  let disposed = false;
  const groupOptions = computed(() =>
    (definition.groups as readonly string[])
      .filter(
        (value) =>
          (value !== "table" || hasTables.value) &&
          (kind !== "top-sale" ||
            view.value !== "no_sales" ||
            value === "product") &&
          (value !== "table_group" || hasTableGroups.value),
      )
      .map((value) => ({
        value,
        label: t(
          (kind === "top-sale"
            ? "saleReports.topViewGroups."
            : "saleSummary.groups.") + value,
        ),
      })),
  );
  const sortOptions = computed(() =>
    (report.value?.columns || [])
      .filter((col) => col.sortable)
      .map((col) => ({ value: col.key, label: columnLabel(col.key) })),
  );
  const visibleColumns = computed(() =>
    (report.value?.columns || []).filter((column) =>
      columnSelection.value.includes(column.key),
    ),
  );
  function toggleColumn(key: string, visible: boolean) {
    if (!visible && visibleColumns.value.length <= 1) return;
    columnSelection.value = (report.value?.columns || [])
      .filter((column) =>
        column.key === key
          ? visible
          : columnSelection.value.includes(column.key),
      )
      .map((column) => column.key);
  }
  async function load(page = 1) {
    cancelGroupChange();
    request?.abort();
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    const query: SaleSummaryQuery = {
      ...applied.value,
      group_by: groupBy.value,
      sort_by: sortBy.value,
      sort_dir: sortDir.value,
      page,
      page_size: Number(pageSize.value),
      ...(kind === "top-sale" ? { top_limit: Number(topLimit.value) } : {}),
      ...(["top-sale", "void-sale"].includes(kind) ? { view: view.value } : {}),
    };
    try {
      const result = await api.report(query, controller.signal);
      if (!controller.signal.aborted) report.value = result;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("saleSummary.loadFailed");
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  function sortColumn(key: string) {
    sortDir.value =
      sortBy.value === key && sortDir.value === "desc" ? "asc" : "desc";
    sortBy.value = key;
  }
  watch(
    view,
    (value) => {
      if (kind === "top-sale") {
        if (value === "no_sales") groupBy.value = "product";
        sortBy.value = value === "no_sales" ? "label" : "total_minor";
        sortDir.value = value === "top" ? "desc" : "asc";
      }
    },
    { flush: "sync" },
  );
  watch(
    [groupBy, topLimit, view, sortBy, sortDir, pageSize],
    (values, previous) => {
      const switching = values
        .slice(0, 3)
        .some((value, index) => value !== previous[index]);
      const columns = saleReportColumns(kind, groupBy.value, view.value);
      if (
        !columns.some(
          (column) => column.sortable && column.key === sortBy.value,
        )
      )
        sortBy.value = definition.sort;
      if (!switching && !groupChangePending.value) {
        void load();
        return;
      }
      cancelGroupChange();
      // A superseded request must not replace the current report during the debounce.
      request?.abort();
      loading.value = false;
      groupChangePending.value = true;
      groupChangeTimer = setTimeout(() => void load(), 1000);
    },
  );
  const currency = computed(
    () => report.value?.meta.currency || store.business.currency,
  );
  const amount = (value: number) =>
    formatPosAmount(value, currency.value === "USD" ? "USD" : "KHR");
  const number = (value: number) =>
    new Intl.NumberFormat(locale.value, { maximumFractionDigits: 3 }).format(
      value,
    );
  function columnLabel(key: string) {
    return reportColumnLabel(
      t,
      kind,
      report.value?.meta.group_by || groupBy.value,
      key,
    );
  }
  const cell = (row: SaleSummaryRow, key: string) =>
    report.value ? reportCell(report.value, row, key, t, amount, number) : "";
  const rowLabel = (row: SaleSummaryRow) => cell(row, "label");
  const metrics = computed(() => {
    if (!report.value) return [];
    const source = report.value;
    const styles = [
      {
        key: "bills",
        icon: "lucide-receipt-text",
        accent: "blue",
        hint: "billsHint",
      },
      {
        key: "quantity",
        icon: "lucide-package",
        accent: "violet",
        hint: "quantityHint",
      },
      {
        key: "guest_cover",
        icon: "lucide-users",
        accent: "amber",
        hint: "guestsHint",
      },
      {
        key: "gross_minor",
        icon: "lucide-banknote",
        accent: "teal",
        hint: "subtotalHint",
      },
      {
        key: "discount_minor",
        icon: "lucide-badge-percent",
        accent: "violet",
        hint: "discountHint",
      },
      {
        key: "tax_minor",
        icon: "lucide-landmark",
        accent: "blue",
        hint: "taxHint",
      },
      {
        key: "total_minor",
        icon: "lucide-wallet",
        accent: "teal",
        hint: "grandTotalHint",
      },
      {
        key: "rounding_minor",
        icon: "lucide-coins",
        accent: "amber",
        hint: "roundingHint",
      },
    ] as const;
    return saleReportMetricKeys(kind, source.meta.view).map((key) => {
      const metric = styles.find((style) => style.key === key)!;
      return {
        ...metric,
        label: reportColumnLabel(
          t,
          kind,
          source.meta.group_by,
          metric.key,
          true,
        ),
        value: reportCell(
          source,
          source.summary,
          metric.key,
          t,
          amount,
          number,
        ),
        description:
          kind === "payment-type-breakdown"
            ? t("saleReports.paymentHints." + metric.key)
            : kind === "void-sale"
              ? t(
                  source.meta.view === "operations"
                    ? "saleReports.operationHint"
                    : "saleReports.voidHint",
                )
              : t("saleSummary." + metric.hint),
      };
    });
  });
  const chart = computed(() =>
    report.value
      ? reportChart(report.value, t)
      : { rows: [], interval: "date" as const },
  );
  const chartRows = computed(() => chart.value.rows);
  const chartInterval = computed(() => chart.value.interval);
  const chartMetricValue = (key: SaleSummaryChartMetric, value: number) =>
    key.endsWith("_minor") ? amount(value) : number(value);
  const chartConfig = computed(() =>
    saleSummaryChartConfig(
      chartMetrics.value,
      (key) => columnLabel(key),
      amount,
      number,
      {
        money: t("saleSummary.chartAmount"),
        number: t("saleSummary.chartCount"),
      },
    ),
  );
  const updatedAt = computed(() =>
    report.value
      ? new Intl.DateTimeFormat(locale.value, {
          timeZone: report.value.meta.timezone,
          hour: "2-digit",
          minute: "2-digit",
        }).format(new Date(report.value.meta.generated_at))
      : "",
  );
  onMounted(async () => {
    const pendingOptions = loadOptions();
    // A remembered table dimension must still be available before its first request.
    if (["table", "table_group"].includes(groupBy.value)) await pendingOptions;
    if (!disposed) void load();
  });
  onBeforeUnmount(() => {
    disposed = true;
    cancelGroupChange();
    request?.abort();
  });
  const exportControls = useSaleSummaryExport(report, kind);
  const reportActions = computed<DropdownOptions>(() => [
    ...exportControls.exportActions.value.map((action) => ({
      ...action,
      disabled:
        !report.value ||
        loading.value ||
        Boolean(error.value) ||
        groupChangePending.value ||
        exportControls.exporting.value,
    })),
    {
      label: t("saleSummary.showHideColumns"),
      icon: "lucide-columns-3",
      disabled: !report.value,
      submenu: [
        ...(report.value?.columns || []).map((column) => ({
          label: columnLabel(column.key),
          switch: true as const,
          switchValue: columnSelection.value.includes(column.key),
          disabled:
            visibleColumns.value.length === 1 &&
            columnSelection.value.includes(column.key),
          onClick: (visible: boolean) => toggleColumn(column.key, visible),
        })),
        {
          label: t("saleSummary.showAllColumns"),
          icon: "lucide-rotate-ccw",
          onClick: () => {
            columnSelection.value = (report.value?.columns || []).map(
              (column) => column.key,
            );
          },
        },
      ],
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
    ...exportControls,
    reportTitle: computed(() => reportText(t, kind, "title")),
    detailTitle: computed(() =>
      reportText(t, kind, "detail", report.value?.meta),
    ),
    detailHelp: computed(() =>
      reportText(t, kind, "detailHelp", report.value?.meta),
    ),
    trendTitle: computed(() =>
      reportText(t, kind, "trend", report.value?.meta),
    ),
    groupByLabel: computed(() =>
      t(kind === "top-sale" ? "saleReports.topViewBy" : "saleSummary.groupBy"),
    ),
    topLimit,
    view,
    viewOptions,
    topLimitOptions,
    reportActions,
    visibleColumns,
    showKpis,
    showChart,
    ...useSaleSummaryPrint(
      report,
      options,
      chartType,
      chartShowValues,
      chartMetrics,
      kind,
    ),
    t,
    draft,
    report,
    loading,
    error,
    validation,
    optionsError,
    loadOptions,
    groupBy,
    groupChangePending,
    groupOptions,
    choices,
    mobileFilters,
    filterSheetOpen,
    restoreFilterFocus,
    openAdvancedSearch,
    restoreAdvancedFocus,
    advancedOpen,
    advancedCount,
    advancedSelectFields,
    basicSelectFields,
    dirty,
    dateScope,
    sortBy,
    sortDir,
    sortOptions,
    sortColumn,
    pageSize,
    apply,
    reset,
    preset,
    load,
    currency,
    amount,
    number,
    rowLabel,
    columnLabel,
    cell,
    metrics,
    chartDataOpen,
    chartType,
    chartShowValues,
    chartTypeOptions,
    tableExpanded,
    selectedSaleId,
    openSaleDetail,
    closeSaleDetail,
    closeExpandedTable,
    restoreChartFocus,
    chartRows,
    chartInterval,
    chartConfig,
    chartMetrics,
    chartMetricOptions,
    chartMetricValue,
    toggleChartMetric,
    hideChartMetrics,
    updatedAt,
  };
}
