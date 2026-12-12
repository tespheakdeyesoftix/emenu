import { computed, onBeforeUnmount, onMounted, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import type { DropdownOptions } from "frappe-ui";
import {
  payrollSummaryEndpoint,
  payrollSummaryGroups,
  payrollSummaryMetrics,
  payrollSummaryOptionsEndpoint,
  type PayrollSummaryMetric,
  type PayrollSummaryOptions,
  type PayrollSummaryResult,
} from "../../../../../../../shared/payrollSummaryReport";
import type {
  PayrollComponent,
  PayrollCurrency,
} from "../../../../../../../shared/employeePayroll";
import { useAdminStore } from "../../../../stores/admin";
import { formatPosAmount, normalizeCurrency } from "../../../../utils/currency";
import { formatSaleTimestamp } from "../../../../utils/salesTable";
import { reportChartConfig } from "../../../reports/sale_reports/services/saleSummaryChartConfig";
import { usePayrollComponentLabel } from "../../composables/useEmployeePayroll";
import {
  isPayrollSummaryAttendanceColumn,
  isPayrollSummaryComponentColumn,
  payrollSummaryAttendanceColumns,
  payrollSummaryCell,
  payrollSummaryChartCurrency,
  payrollSummaryChartRows,
  payrollSummaryColors,
  payrollSummaryColumns,
  payrollSummaryComponentColumns,
  payrollSummaryGroupLabels,
  payrollSummaryIncludesColumns,
  payrollSummaryMetricLabels,
  payrollSummaryTotals,
} from "../payrollSummaryPresentation";
import { usePayrollSummaryFilters } from "./usePayrollSummaryFilters";
import { usePayrollSummaryOutput } from "./usePayrollSummaryOutput";
import {
  payrollSummaryChartTypes,
  usePayrollSummaryPreferences,
} from "./usePayrollSummaryPreferences";

type Query = Pick<PayrollSummaryResult, "filters" | "group" | "sort">;

const kpiStyle = {
  employees: ["lucide-users", "blue"],
  payslips: ["lucide-receipt-text", "blue"],
  gross_minor: ["lucide-banknote", "violet"],
  deductions_minor: ["lucide-minus-circle", "red"],
  net_minor: ["lucide-wallet", "teal"],
  paid_minor: ["lucide-circle-check", "teal"],
  outstanding_minor: ["lucide-clock", "amber"],
} satisfies Record<PayrollSummaryMetric, [string, string]>;

export function usePayrollSummaryReport() {
  const store = useAdminStore();
  const { t, locale } = useI18n();
  const componentLabel = usePayrollComponentLabel();
  const filters = usePayrollSummaryFilters(() => void load());
  const { applied, draft, branches, defaultBranch } = filters;
  const report = ref<PayrollSummaryResult>();
  const loading = ref(false);
  const loadingOptions = ref(false);
  const error = ref("");
  const optionsError = ref("");
  const {
    group,
    visibleKeys,
    showKpis,
    showChart,
    chartType,
    chartShowValues,
    chartMetrics,
  } = usePayrollSummaryPreferences();
  const groupOptions = computed(() =>
    payrollSummaryGroups.map((value) => ({
      value,
      label: t(payrollSummaryGroupLabels[value]),
    })),
  );
  const sortBy = ref("label");
  const sortDir = ref<"asc" | "desc">("desc");
  const pageSize = ref(25);
  const tableExpanded = ref(false);
  const columnsOpen = ref(false);
  const components = ref<PayrollComponent[]>([]);
  const componentColumns = computed(() =>
    payrollSummaryComponentColumns(components.value),
  );
  const allColumns = computed(() => [
    ...payrollSummaryColumns.slice(0, 3),
    ...payrollSummaryAttendanceColumns,
    ...componentColumns.value,
    ...payrollSummaryColumns.slice(3),
  ]);
  const visibleColumns = computed(() => {
    const visible = allColumns.value.filter(({ key }) =>
      visibleKeys.value.includes(key),
    );
    return visible.length ? visible : payrollSummaryColumns;
  });
  const shownKeys = computed(() => visibleColumns.value.map(({ key }) => key));
  const showAttendance = computed(() =>
    shownKeys.value.some(isPayrollSummaryAttendanceColumn),
  );
  const showComponents = computed(() =>
    shownKeys.value.some(isPayrollSummaryComponentColumn),
  );
  let request: AbortController | undefined;
  let optionsRequest: AbortController | undefined;

  async function query(
    source: Query,
    page: number,
    size: number,
    output: "paged" | "export" | "print",
    signal: AbortSignal,
    columns: string[],
  ): Promise<PayrollSummaryResult> {
    const params = new URLSearchParams({
      ...source.filters,
      group: source.group,
      sort_by: source.sort.by,
      sort_dir: source.sort.direction,
      page: String(page),
      page_size: String(size),
      output,
    });
    if (columns.some(isPayrollSummaryAttendanceColumn))
      params.set("attendance", "1");
    if (columns.some(isPayrollSummaryComponentColumn))
      params.set("components", "1");
    return store.request(`${payrollSummaryEndpoint}?${params}`, { signal });
  }
  async function load(page = 1) {
    request?.abort();
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    try {
      const result = await query(
        {
          filters: applied.value,
          group: group.value,
          sort: {
            by: sortBy.value as Query["sort"]["by"],
            direction: sortDir.value,
          },
        },
        page,
        pageSize.value,
        "paged",
        controller.signal,
        shownKeys.value,
      );
      if (!controller.signal.aborted) report.value = result;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("saleSummary.loadFailed");
    } finally {
      if (request === controller) loading.value = false;
    }
  }
  function selectWorkspaceBranch() {
    draft.branchId = defaultBranch();
    applied.value = { ...applied.value, branchId: draft.branchId };
  }
  async function loadOptions() {
    optionsRequest?.abort();
    const controller = new AbortController();
    optionsRequest = controller;
    loadingOptions.value = true;
    optionsError.value = "";
    try {
      const result: PayrollSummaryOptions = await store.request(
        payrollSummaryOptionsEndpoint,
        { signal: controller.signal },
      );
      if (controller.signal.aborted) return;
      branches.value = result.branches;
      components.value = result.components;
      selectWorkspaceBranch();
    } catch (cause) {
      if (!controller.signal.aborted)
        optionsError.value =
          cause instanceof Error ? cause.message : t("saleSummary.loadFailed");
    } finally {
      if (optionsRequest === controller) loadingOptions.value = false;
    }
    if (!controller.signal.aborted) void load();
  }
  onMounted(loadOptions);
  onBeforeUnmount(() => {
    request?.abort();
    optionsRequest?.abort();
  });
  watch(
    () => store.defaultBranchId,
    () => {
      if (!loadingOptions.value) {
        selectWorkspaceBranch();
        void load();
      }
    },
  );
  watch([group, sortBy, sortDir, pageSize], () => {
    if (!loadingOptions.value) void load();
  });
  watch([columnsOpen, showAttendance, showComponents, loading], () => {
    const source = report.value;
    if (
      !columnsOpen.value &&
      !loading.value &&
      !loadingOptions.value &&
      !error.value &&
      source &&
      !payrollSummaryIncludesColumns(source, shownKeys.value)
    ) {
      void load(source.pagination.page);
    }
  });
  function sortColumn(key: string) {
    sortDir.value =
      sortBy.value === key && sortDir.value === "desc" ? "asc" : "desc";
    sortBy.value = key;
  }

  const columnLabel = (
    key: string,
    dimension = report.value?.group || group.value,
  ) => {
    if (key === "label") return t(payrollSummaryGroupLabels[dimension]);
    if (isPayrollSummaryAttendanceColumn(key)) return t(key);
    if (isPayrollSummaryComponentColumn(key)) {
      const component = components.value.find(
        ({ code }) => key === `component:${code}`,
      );
      return component ? componentLabel(component) : key;
    }
    return t(payrollSummaryMetricLabels[key as PayrollSummaryMetric]);
  };
  const sortOptions = computed(() =>
    payrollSummaryColumns.map(({ key }) => ({
      value: key,
      label: columnLabel(key),
    })),
  );
  const columnGroups = computed(() =>
    [
      {
        label: t("payrollSummary.summaryColumns"),
        columns: payrollSummaryColumns,
      },
      {
        label: t("payroll.attendance"),
        columns: payrollSummaryAttendanceColumns,
      },
      {
        label: t("nav.employeeSalaryComponents"),
        columns: componentColumns.value,
      },
    ].map(({ label, columns }) => ({
      label,
      columns: columns.map(({ key }) => ({ key, label: columnLabel(key) })),
    })),
  );
  function toggleColumns(keys: string[], visible: boolean) {
    const next = visible
      ? [...new Set([...shownKeys.value, ...keys])]
      : shownKeys.value.filter((key) => !keys.includes(key));
    if (next.length) visibleKeys.value = next;
  }
  const chartDataOpen = ref(false);
  const chartCurrency = computed(() =>
    payrollSummaryChartCurrency(
      report.value,
      normalizeCurrency(store.business.currency),
    ),
  );
  const number = (value: number) =>
    new Intl.NumberFormat(locale.value).format(value);
  const metricFormat = (key: PayrollSummaryMetric, value: number) =>
    key.endsWith("_minor")
      ? formatPosAmount(value, chartCurrency.value)
      : number(value);
  const metricOptions = computed(() =>
    payrollSummaryMetrics.map((value) => ({
      value,
      label: columnLabel(value),
      color: payrollSummaryColors[value],
    })),
  );
  const chartTypes = computed(() =>
    payrollSummaryChartTypes.map((value) => ({
      value,
      label: t("saleSummary.chartTypes." + value),
    })),
  );
  function toggleMetric(key: PayrollSummaryMetric, visible: boolean) {
    chartMetrics.value = payrollSummaryMetrics.filter((metric) =>
      metric === key ? visible : chartMetrics.value.includes(metric),
    );
  }
  function hideMetrics(keys: string[]) {
    chartMetrics.value = chartMetrics.value.filter(
      (metric) => !keys.includes(metric),
    );
  }
  const chartRows = computed(() =>
    report.value
      ? payrollSummaryChartRows(report.value, chartCurrency.value)
      : [],
  );
  function chartConfigFor(
    keys: PayrollSummaryMetric[],
    currency: PayrollCurrency,
  ) {
    return reportChartConfig(
      keys,
      columnLabel,
      payrollSummaryColors,
      (value) => formatPosAmount(value, currency),
      number,
      { money: currency, number: t("saleSummary.chartCount") },
    );
  }
  const chartConfig = computed(() =>
    chartConfigFor(chartMetrics.value, chartCurrency.value),
  );
  const totalRows = computed(() =>
    report.value
      ? payrollSummaryTotals(report.value, t("saleSummary.allResults"))
      : [],
  );
  const cell = (row: PayrollSummaryResult["rows"][number], key: string) =>
    payrollSummaryCell(row, key, report.value?.group || group.value, number);
  function kpis(source: PayrollSummaryResult) {
    return payrollSummaryMetrics.map((key) => {
      const [icon, accent] = kpiStyle[key];
      const value = source.totals
        .map((row) => {
          const formatted = key.endsWith("_minor")
            ? formatPosAmount(row[key], row.currency)
            : number(row[key]);
          return !key.endsWith("_minor") && source.totals.length > 1
            ? `${formatted} ${row.currency}`
            : formatted;
        })
        .join(" · ");
      return {
        key,
        icon,
        accent,
        label: columnLabel(key),
        value: value || "—",
        description: "",
      };
    });
  }
  const metrics = computed(() => (report.value ? kpis(report.value) : []));
  const updatedAt = computed(() =>
    report.value
      ? formatSaleTimestamp(report.value.generatedAt, report.value.timezone)
      : "",
  );
  const output = usePayrollSummaryOutput({
    report,
    branches,
    chartType,
    chartShowValues,
    chartMetrics,
    chartConfigFor,
    number,
    kpis,
    columnLabel,
    allColumns,
    visibleColumns,
    fetchAll: (source, mode, signal, columns) => {
      if (
        source.rows.length === source.pagination.total &&
        payrollSummaryIncludesColumns(source, columns)
      )
        return Promise.resolve(source);
      return query(source, 1, 100, mode, signal, columns);
    },
  });
  const reportActions = computed<DropdownOptions>(() => [
    {
      label: t("saleSummary.exportExcel"),
      icon: "lucide-file-spreadsheet",
      onClick: output.exportExcel,
      disabled:
        !report.value ||
        loading.value ||
        !!error.value ||
        output.exporting.value,
    },
    {
      label: t("saleSummary.showHideColumns"),
      icon: "lucide-columns-3",
      disabled: !report.value,
      onClick: () => {
        columnsOpen.value = true;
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
    loading,
    loadingOptions,
    error,
    optionsError,
    group,
    groupOptions,
    load,
    loadOptions,
    showKpis,
    showChart,
    chartType,
    chartTypes,
    chartShowValues,
    chartDataOpen,
    chartCurrency,
    chartMetrics,
    chartRows,
    chartConfig,
    metricOptions,
    metricFormat,
    toggleMetric,
    hideMetrics,
    sortBy,
    sortDir,
    pageSize,
    tableExpanded,
    sortColumn,
    sortOptions,
    visibleColumns,
    columnsOpen,
    columnGroups,
    shownKeys,
    toggleColumns,
    totalRows,
    columnLabel,
    cell,
    metrics,
    updatedAt,
    reportActions,
  };
}
