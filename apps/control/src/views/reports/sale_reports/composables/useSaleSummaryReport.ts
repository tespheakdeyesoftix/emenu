import {
  saleReportDefinitions,
  saleReportChartMetrics,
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
  reactive,
  ref,
  watch,
} from "vue";
import { useI18n } from "vue-i18n";
import type { DropdownOptions } from "frappe-ui";
import {
  SALE_SUMMARY_MAX_DAYS,
  type SaleSummaryFilters,
  type SaleSummaryOptions,
} from "../../../../../../../shared/saleSummaryReport";
import { useAdminStore } from "../../../../stores/admin";
import { formatPosAmount } from "../../../../utils/currency";
import { formatBusinessDate } from "../../../../utils/salesTable";
import { saleSummaryApi } from "../services/saleSummaryApi";
import { formatSaleSummaryDatedName } from "../services/saleSummaryFormatting";
import { useSaleSummaryPrint } from "./useSaleSummaryPrint";
import { useSaleSummaryExport } from "./useSaleSummaryExport";
import { useSaleSummaryPreferences } from "./useSaleSummaryPreferences";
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
  const {
    showKpis,
    showChart,
    chartType,
    chartShowValues,
    chartMetrics,
    visibleColumns: columnSelection,
  } = useSaleSummaryPreferences(kind);
  const api = saleSummaryApi(store.request, kind);
  watch(
    chartMetrics,
    (keys) => {
      const valid = keys.filter((key) =>
        saleReportChartMetrics(kind).includes(key),
      );
      if (valid.length !== keys.length) chartMetrics.value = valid;
    },
    { immediate: true },
  );
  function today() {
    const parts = new Intl.DateTimeFormat("en-CA", {
      timeZone: store.business.timezone || "Asia/Phnom_Penh",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
    }).formatToParts(new Date());
    return ["year", "month", "day"]
      .map((key) => parts.find((p) => p.type === key)!.value)
      .join("-");
  }
  const defaults = (): SaleSummaryFilters => ({
    from: today().slice(0, 8) + "01",
    to: today(),
    branch_id: "",
    profile_id: "",
    customer_id: "",
    table_id: "",
    table_group_id: "",
    sale_type: "",
    payment_type_id: "",
    revenue_group: "",
    working_day_id: "",
    shift_id: "",
    reversals: "include",
  });
  const draft = reactive(defaults());
  const mobileQuery = window.matchMedia("(max-width: 767px)");
  const mobileFilters = ref(mobileQuery.matches);
  const filterSheetOpen = ref(false);
  function updateMobileFilters() {
    mobileFilters.value = mobileQuery.matches;
    if (!mobileFilters.value) filterSheetOpen.value = false;
  }
  function restoreFilterFocus() {
    if (advancedOpen.value) return;
    document.getElementById("sale-summary-filter-trigger")?.focus();
  }
  function openAdvancedSearch() {
    filterSheetOpen.value = false;
    advancedOpen.value = true;
  }
  function restoreAdvancedFocus() {
    document
      .getElementById(
        mobileFilters.value
          ? "sale-summary-filter-trigger"
          : "summary-advanced-trigger",
      )
      ?.focus();
  }
  const applied = ref(defaults());
  const groupBy = ref<string>(definition.group);
  const topLimit = ref<number>(10);
  const topLimitOptions = computed(() =>
    topSaleLimits.map((value) => ({
      value,
      label: t("saleReports.topLimit", { count: value }),
    })),
  );
  const groupChangePending = ref(false);
  let groupChangeTimer: ReturnType<typeof setTimeout> | undefined;
  function cancelGroupChange() {
    clearTimeout(groupChangeTimer);
    groupChangeTimer = undefined;
    groupChangePending.value = false;
  }
  const sortBy = ref<string>(definition.sort),
    sortDir = ref<"asc" | "desc">(
      kind === "hourly-sale-summary" ? "asc" : "desc",
    );
  const pageSize = ref(25),
    advancedOpen = ref(false),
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
    saleReportChartMetrics(kind).map((value) => ({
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
    error = ref(""),
    validation = ref(""),
    optionsError = ref("");
  const options = ref<SaleSummaryOptions>({
    branches: [],
    profiles: [],
    customers: [],
    tables: [],
    table_groups: [],
    sale_types: [],
    payment_types: [],
    revenue_groups: [],
    working_days: [],
    cashier_shifts: [],
  });
  let request: AbortController | undefined,
    optionsRequest: AbortController | undefined;
  const dirty = computed(
    () => JSON.stringify(draft) !== JSON.stringify(applied.value),
  );
  const dateScope = computed(() =>
    t("saleSummary.scope", {
      from: formatBusinessDate(report.value?.meta.filters.from || draft.from),
      to: formatBusinessDate(report.value?.meta.filters.to || draft.to),
    }),
  );
  const hasTables = computed(() => options.value.tables.length > 0);
  const basicSelectFields = computed(() =>
    (["branch_id", "profile_id"] as const).filter(
      (key) => key !== "branch_id" || options.value.branches.length > 1,
    ),
  );
  const hasTableGroups = computed(() => options.value.table_groups.length > 0);
  const advancedSelectFields = computed(() =>
    (
      [
        "revenue_group",
        "sale_type",
        "table_group_id",
        "table_id",
        "payment_type_id",
        "reversals",
      ] as const
    ).filter(
      (key) =>
        (key !== "table_id" || hasTables.value) &&
        (key !== "table_group_id" || hasTableGroups.value),
    ),
  );
  const advancedCount = computed(
    () =>
      [
        "table_id",
        "table_group_id",
        "sale_type",
        "payment_type_id",
        "revenue_group",
        "working_day_id",
        "shift_id",
      ].filter((key) => draft[key as keyof SaleSummaryFilters]).length +
      Number(draft.reversals !== "include"),
  );
  const choices = computed(() => {
    const all = (rows: { id: string; name: string }[]) => [
      { label: t("saleSummary.all"), value: "" },
      ...rows.map((row) => ({ label: row.name, value: row.id })),
    ];
    return {
      branch_id: all(options.value.branches),
      profile_id: all(
        options.value.profiles.filter(
          (row) => !draft.branch_id || row.branch_id === draft.branch_id,
        ),
      ),
      customer_id: all(options.value.customers),
      table_id: all(
        options.value.tables.map((row) => ({
          id: row.id,
          name: [row.branch_name, row.label || row.code]
            .filter(Boolean)
            .join(" · "),
        })),
      ),
      table_group_id: all(
        options.value.table_groups.filter(
          (row) => !draft.branch_id || row.branch_id === draft.branch_id,
        ),
      ),
      sale_type: all(options.value.sale_types),
      payment_type_id: all(options.value.payment_types),
      revenue_group: all(options.value.revenue_groups),
      working_day_id: all(
        options.value.working_days
          .filter(
            (row) => !draft.branch_id || row.branch_id === draft.branch_id,
          )
          .map((row) => ({
            ...row,
            name: formatSaleSummaryDatedName(row.name),
          })),
      ),
      shift_id: all(
        options.value.cashier_shifts
          .filter(
            (row) =>
              (!draft.branch_id || row.branch_id === draft.branch_id) &&
              (!draft.profile_id || row.profile_id === draft.profile_id) &&
              (!draft.working_day_id ||
                row.working_day_id === draft.working_day_id),
          )
          .map((row) => ({
            ...row,
            name: formatSaleSummaryDatedName(row.name),
          })),
      ),
      reversals: ["include", "exclude", "only"].map((value) => ({
        value,
        label: t("saleSummary." + value),
      })),
    };
  });
  watch(
    () => draft.branch_id,
    () => {
      draft.profile_id = "";
      draft.table_id = "";
      draft.table_group_id = "";
      draft.working_day_id = "";
      draft.shift_id = "";
    },
  );
  watch([() => draft.profile_id, () => draft.working_day_id], () => {
    if (
      draft.shift_id &&
      !choices.value.shift_id.some((row) => row.value === draft.shift_id)
    )
      draft.shift_id = "";
  });
  const groupOptions = computed(() =>
    (definition.groups as readonly string[])
      .filter(
        (value) =>
          (value !== "table" || hasTables.value) &&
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
  function apply() {
    const validDate = (value: string) =>
      /^\d{4}-\d{2}-\d{2}$/.test(value) &&
      Number.isFinite(Date.parse(value)) &&
      new Date(value).toISOString().slice(0, 10) === value;
    const days = (Date.parse(draft.to) - Date.parse(draft.from)) / 86400000 + 1;
    if (
      !validDate(draft.from) ||
      !validDate(draft.to) ||
      days < 1 ||
      days > SALE_SUMMARY_MAX_DAYS
    ) {
      validation.value = t("saleSummary.invalidRange");
      return;
    }
    validation.value = "";
    applied.value = { ...draft };
    filterSheetOpen.value = false;
    advancedOpen.value = false;
    void load();
  }
  function reset() {
    Object.assign(draft, defaults());
    apply();
  }
  function preset(value: "today" | "week" | "month") {
    draft.to = today();
    draft.from =
      value === "today"
        ? draft.to
        : value === "month"
          ? draft.to.slice(0, 8) + "01"
          : new Date(Date.parse(draft.to) - 6 * 86400000)
              .toISOString()
              .slice(0, 10);
  }
  async function loadOptions() {
    optionsRequest?.abort();
    const controller = new AbortController();
    optionsRequest = controller;
    optionsError.value = "";
    try {
      const result = await api.options(controller.signal);
      if (!controller.signal.aborted) options.value = result;
    } catch (cause) {
      if (!controller.signal.aborted)
        optionsError.value =
          cause instanceof Error ? cause.message : t("saleSummary.loadFailed");
    }
  }
  function sortColumn(key: string) {
    sortDir.value =
      sortBy.value === key && sortDir.value === "desc" ? "asc" : "desc";
    sortBy.value = key;
  }
  watch([groupBy, topLimit], () => {
    cancelGroupChange();
    // A superseded request must not replace the current report during the debounce.
    request?.abort();
    loading.value = false;
    groupChangePending.value = true;
    groupChangeTimer = setTimeout(() => void load(), 1000);
  });
  watch([sortBy, sortDir, pageSize], () => void load());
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
  const metrics = computed(() =>
    report.value
      ? (
          [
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
          ] as const
        )
          .filter(
            (metric) =>
              kind !== "payment-type-breakdown" ||
              !["guest_cover", "tax_minor"].includes(metric.key),
          )
          .map((metric) => ({
            ...metric,
            label: reportColumnLabel(t, kind, groupBy.value, metric.key, true),
            value: metric.key.endsWith("_minor")
              ? amount(report.value!.summary[metric.key])
              : number(report.value!.summary[metric.key]),
            description:
              kind === "payment-type-breakdown"
                ? t("saleReports.paymentHints." + metric.key)
                : kind === "void-sale"
                  ? t("saleReports.voidHint")
                  : t("saleSummary." + metric.hint),
          }))
      : [],
  );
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
  onMounted(() => {
    mobileQuery.addEventListener("change", updateMobileFilters);
    void loadOptions();
    void load();
  });
  onBeforeUnmount(() => {
    cancelGroupChange();
    mobileQuery.removeEventListener("change", updateMobileFilters);
    request?.abort();
    optionsRequest?.abort();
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
