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
import { useAdminStore } from "../../../../stores/admin";
import {
  defaultPivotLayout,
  defaultPivotSort,
  emptyPivotExpansion,
  pivotDimensions,
  pivotMeasures,
  validatePivotLayout,
  type PivotDimension,
  type PivotLayout,
  type PivotMeasure,
  type PivotQuery,
  type PivotReport,
} from "../../../../../../../shared/saleAnalytics";
import { saleAnalyticsApi } from "../services/saleAnalyticsApi";
import {
  defaultAnalyticsPreferences,
  normalizeAnalyticsPreferences,
} from "../services/saleAnalyticsPreferences";
import {
  pivotChartView,
  pivotDimensionLabel,
  pivotMeasureLabel,
  pivotNodeLabel,
  pivotValue,
} from "../services/saleAnalyticsPresentation";
import { useSaleReportFilters } from "./useSaleReportFilters";
import { useSaleAnalyticsOutput } from "./useSaleAnalyticsOutput";
const clone = <T>(value: T): T => JSON.parse(JSON.stringify(value));

export function useSaleAnalytics() {
  const { t, locale } = useI18n(),
    store = useAdminStore(),
    api = saleAnalyticsApi(store.request);
  const report = ref<PivotReport>(),
    loading = ref(false),
    error = ref(""),
    pending = ref(false),
    settingsOpen = ref(false),
    expanded = ref(false);
  let disposed = false,
    mounted = false,
    request: AbortController | undefined,
    timer: ReturnType<typeof setTimeout> | undefined;
  const filters = useSaleReportFilters(
    api.options,
    () => {
      expansion.value = emptyPivotExpansion();
      rowPage.value = 1;
      columnPage.value = 1;
      void load();
    },
    validateAvailability,
    () => report.value?.meta.filters,
  );
  const prefs = reactive(
    defaultAnalyticsPreferences(filters.mobileFilters.value),
  );
  const storageKey = computed(() =>
    store.business.id && store.user.id
      ? `sale-analytics-layout-v1:${store.business.id}:${store.user.id}`
      : "",
  );
  let restoring = false;
  watch(
    storageKey,
    (key) => {
      let saved: unknown;
      try {
        saved = key ? JSON.parse(localStorage.getItem(key) || "null") : null;
      } catch {}
      restoring = true;
      try {
        Object.assign(
          prefs,
          normalizeAnalyticsPreferences(saved, filters.mobileFilters.value),
        );
      } finally {
        restoring = false;
      }
      if (mounted) {
        cancelTimer();
        request?.abort();
        report.value = undefined;
        appliedQuery.value = undefined;
        Object.assign(filters.draft, filters.defaults());
        filters.applied.value = filters.defaults();
        expansion.value = emptyPivotExpansion();
        rowPage.value = 1;
        columnPage.value = 1;
        settingsOpen.value = false;
        void filters.loadOptions().then(() => {
          if (!disposed && key === storageKey.value) void load();
        });
      }
    },
    { immediate: true, flush: "sync" },
  );
  watch(
    prefs,
    (value) => {
      if (restoring || !storageKey.value) return;
      try {
        localStorage.setItem(storageKey.value, JSON.stringify(value));
      } catch {}
    },
    { flush: "sync" },
  );
  const draftLayout = ref<PivotLayout>(defaultPivotLayout());
  const expansion = ref(emptyPivotExpansion()),
    rowPage = ref(1),
    columnPage = ref(1),
    rowPageSize = ref(25);
  const appliedQuery = ref<PivotQuery>();
  const dimensions = computed(() =>
    pivotDimensions
      .filter(
        (d) =>
          (d !== "table" || filters.hasTables.value) &&
          (d !== "table_group" || filters.hasTableGroups.value),
      )
      .map((value) => ({ value, label: pivotDimensionLabel(t, value) })),
  );
  function validateAvailability() {
    const valid = new Set(dimensions.value.map((d) => d.value));
    if (
      [...prefs.layout.rows, ...prefs.layout.columns].some((d) => !valid.has(d))
    ) {
      prefs.layout = defaultPivotLayout();
      prefs.sort = defaultPivotSort(prefs.layout.rows);
      expansion.value = emptyPivotExpansion();
    }
  }
  const dimensionChoices = (axis: "rows" | "columns", level: number) => {
    const current = draftLayout.value[axis][level],
      used = [...draftLayout.value.rows, ...draftLayout.value.columns].filter(
        (d) => d !== current,
      );
    return [
      ...(level === 1 ? [{ value: "", label: t("saleAnalytics.none") }] : []),
      ...dimensions.value.filter((d) => !used.includes(d.value)),
    ];
  };
  function setLevel(axis: "rows" | "columns", level: number, value: string) {
    const values = [...draftLayout.value[axis]];
    if (value) values[level] = value as PivotDimension;
    else values.splice(level, 1);
    draftLayout.value[axis] = values;
  }
  function toggleMeasure(key: PivotMeasure, visible: boolean) {
    draftLayout.value.measures = pivotMeasures.filter((m) =>
      m === key ? visible : draftLayout.value.measures.includes(m),
    );
  }
  const layoutError = computed(() => {
    try {
      validatePivotLayout(draftLayout.value);
      return "";
    } catch (cause) {
      return cause instanceof Error
        ? cause.message
        : t("saleAnalytics.invalidLayout");
    }
  });
  function openSettings() {
    draftLayout.value = clone(prefs.layout);
    settingsOpen.value = true;
  }
  function applyLayout() {
    if (layoutError.value) return;
    prefs.layout = validatePivotLayout(draftLayout.value);
    prefs.sort = defaultPivotSort(prefs.layout.rows);
    if (!prefs.layout.measures.includes(prefs.sort.measure))
      prefs.sort.measure = prefs.layout.measures[0];
    if (!prefs.layout.measures.includes(prefs.chartMeasure))
      prefs.chartMeasure = prefs.layout.measures[0];
    prefs.chartSeries = [];
    expansion.value = emptyPivotExpansion();
    rowPage.value = 1;
    columnPage.value = 1;
    settingsOpen.value = false;
    schedule();
  }
  function swapAxes() {
    prefs.layout = {
      ...prefs.layout,
      rows: [...prefs.layout.columns],
      columns: [...prefs.layout.rows],
    };
    prefs.sort = defaultPivotSort(prefs.layout.rows);
    if (!prefs.layout.measures.includes(prefs.sort.measure))
      prefs.sort.measure = prefs.layout.measures[0];
    prefs.chartSeries = [];
    expansion.value = emptyPivotExpansion();
    rowPage.value = 1;
    columnPage.value = 1;
    schedule();
  }
  function cancelTimer() {
    clearTimeout(timer);
    timer = undefined;
    pending.value = false;
  }
  function schedule() {
    cancelTimer();
    request?.abort();
    loading.value = false;
    pending.value = true;
    timer = setTimeout(() => void load(), 1000);
  }
  async function load() {
    cancelTimer();
    request?.abort();
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    const query: PivotQuery = {
      filters: { ...filters.applied.value },
      layout: clone(prefs.layout),
      expansion: clone(expansion.value),
      sort: clone(prefs.sort),
      rowPage: rowPage.value,
      columnPage: columnPage.value,
      rowPageSize: Number(rowPageSize.value),
      columnPageSize: Number(prefs.columnPageSize),
    };
    try {
      const result = await api.query(query, controller.signal);
      if (!controller.signal.aborted) {
        report.value = result;
        appliedQuery.value = { ...query, filters: result.meta.filters };
        rowPage.value = result.pagination.rows.page;
        columnPage.value = result.pagination.columns.page;
        prefs.sort = result.sort;
      }
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("saleSummary.loadFailed");
    } finally {
      if (request === controller) loading.value = false;
    }
  }
  function toggleGroup(axis: "rows" | "columns", key: string) {
    const keys = expansion.value[axis];
    expansion.value[axis] = keys.includes(key)
      ? keys.filter((k) => k !== key)
      : [...keys, key];
    void load();
  }
  function expandAll(axis: "rows" | "columns", value: boolean) {
    expansion.value[axis] = [];
    if (axis === "rows") {
      expansion.value.allRows = value;
      rowPage.value = 1;
    } else {
      expansion.value.allColumns = value;
      columnPage.value = 1;
    }
    void load();
  }
  function page(axis: "rows" | "columns", value: number) {
    if (axis === "rows") rowPage.value = value;
    else columnPage.value = value;
    void load();
  }
  function resize(axis: "rows" | "columns", value: number) {
    if (axis === "rows") {
      rowPageSize.value = Number(value);
      rowPage.value = 1;
    } else {
      prefs.columnPageSize = Number(value);
      columnPage.value = 1;
    }
    void load();
  }
  function sortCell(column: string, measure: PivotMeasure) {
    const target = column === "__total" ? "total" : "cell";
    prefs.sort = {
      target,
      measure,
      columnKey: target === "cell" ? column : "",
      direction:
        prefs.sort.target === target &&
        prefs.sort.columnKey === (target === "cell" ? column : "") &&
        prefs.sort.measure === measure &&
        prefs.sort.direction === "desc"
          ? "asc"
          : "desc",
    };
    rowPage.value = 1;
    void load();
  }
  function sortLabel() {
    prefs.sort = {
      ...prefs.sort,
      target: "label",
      columnKey: "",
      direction:
        prefs.sort.target === "label" && prefs.sort.direction === "asc"
          ? "desc"
          : "asc",
    };
    rowPage.value = 1;
    void load();
  }
  function changeSort(
    target: string,
    measure: PivotMeasure,
    direction: "asc" | "desc",
  ) {
    prefs.sort = {
      target:
        target === "label" ? "label" : target === "total" ? "total" : "cell",
      columnKey: ["label", "total"].includes(target) ? "" : target,
      measure,
      direction,
    };
    rowPage.value = 1;
    void load();
  }
  const chart = computed<ReturnType<typeof pivotChartView>>(() =>
    report.value
      ? pivotChartView(
          report.value,
          prefs.chartAxis,
          prefs.chartMeasure,
          prefs.chartSeries,
          t,
          locale.value,
        )
      : { axis: "rows", rows: [], series: [], available: [] },
  );
  function toggleSeries(key: string, value: boolean) {
    const selected = chart.value.series.map((s) => s.id);
    if (value && selected.length >= 5) return;
    const result = value
      ? [...selected, key]
      : selected.filter((s) => s !== key);
    if (result.length) prefs.chartSeries = result;
  }
  const label = (node: Parameters<typeof pivotNodeLabel>[0], full = true) =>
    pivotNodeLabel(node, t, locale.value, full);
  const measureLabel = (key: PivotMeasure) => pivotMeasureLabel(t, key);
  const cell = (
    values: Parameters<typeof pivotValue>[0],
    measure: PivotMeasure,
  ) =>
    pivotValue(
      values,
      measure,
      report.value?.meta.currency || store.business.currency,
      locale.value,
    );
  const axisLabel = (axis: "rows" | "columns") =>
    prefs.layout[axis].map((d) => pivotDimensionLabel(t, d)).join(" › ");
  const kpis = computed(() =>
    report.value
      ? pivotMeasures.map((key, i) => ({
          key,
          label: t("saleSummary.kpis." + key),
          value: cell(report.value!.summary, key),
          accent: ["blue", "violet", "amber", "teal", "violet", "blue", "teal"][
            i
          ],
          icon: [
            "lucide-receipt-text",
            "lucide-package",
            "lucide-users",
            "lucide-banknote",
            "lucide-badge-percent",
            "lucide-landmark",
            "lucide-wallet",
          ][i],
          description: t(
            "saleSummary." +
              [
                "billsHint",
                "quantityHint",
                "guestsHint",
                "subtotalHint",
                "discountHint",
                "taxHint",
                "grandTotalHint",
              ][i],
          ),
        }))
      : [],
  );
  async function closeExpanded() {
    expanded.value = false;
    await nextTick();
    document.getElementById("sale-analytics-expand")?.focus();
  }
  const snapshot = async (
    output: "print" | "export",
    signal: AbortSignal,
    currentColumnsOnly = false,
    measures?: PivotMeasure[],
  ) => {
    if (!appliedQuery.value) throw Error(t("saleSummary.loadFailed"));
    const query = clone(appliedQuery.value);
    if (measures) query.layout.measures = [...measures];
    return api.query({ ...query, output, currentColumnsOnly }, signal);
  };
  const outputs = useSaleAnalyticsOutput(
    report,
    snapshot,
    chart,
    prefs,
    filters.options,
  );
  const actions = computed<DropdownOptions>(() => [
    {
      label: t("saleSummary.exportExcel"),
      icon: "lucide-file-spreadsheet",
      disabled:
        !report.value ||
        !!error.value ||
        loading.value ||
        pending.value ||
        outputs.outputBusy.value,
      onClick: outputs.exportExcel,
    },
    {
      label: t("saleAnalytics.values"),
      icon: "lucide-columns-3",
      onClick: openSettings,
    },
    ...(["showKpis", "showChart"] as const).map((key) => ({
      label: t("saleSummary." + key),
      switch: true as const,
      switchValue: prefs[key],
      onClick: (value: boolean) => {
        prefs[key] = value;
      },
    })),
  ]);
  onMounted(async () => {
    mounted = true;
    await filters.loadOptions();
    if (!disposed) void load();
  });
  onBeforeUnmount(() => {
    disposed = true;
    mounted = false;
    cancelTimer();
    request?.abort();
  });
  return {
    t,
    locale,
    ...filters,
    ...outputs,
    prefs,
    report,
    loading,
    error,
    pending,
    settingsOpen,
    expanded,
    draftLayout,
    layoutError,
    dimensions,
    dimensionChoices,
    setLevel,
    toggleMeasure,
    openSettings,
    applyLayout,
    swapAxes,
    load,
    toggleGroup,
    expandAll,
    page,
    resize,
    sortCell,
    sortLabel,
    changeSort,
    chart,
    toggleSeries,
    label,
    measureLabel,
    cell,
    axisLabel,
    kpis,
    closeExpanded,
    actions,
  };
}
