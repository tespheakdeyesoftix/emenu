import { computed, onBeforeUnmount, reactive, ref, watch, type Ref } from "vue";
import { useI18n } from "vue-i18n";
import {
  pivotMeasures,
  type PivotMeasure,
  type PivotReport,
} from "../../../../../../../shared/saleAnalytics";
import type { SaleSummaryOptions } from "../../../../../../../shared/saleSummaryReport";
import { useAdminStore } from "../../../../stores/admin";
import { formatBusinessDate } from "../../../../utils/salesTable";
import { formatSaleSummaryDatedName } from "../services/saleSummaryFormatting";
import {
  pivotChartView,
  pivotDimensionLabel,
  pivotMeasureLabel,
  pivotValue,
} from "../services/saleAnalyticsPresentation";
import type { AnalyticsPreferences } from "../services/saleAnalyticsPreferences";
import type { SaleSummaryPrintOptions } from "../services/saleSummaryPrintHtml";
import {
  saleAnalyticsExcel,
  saleAnalyticsPrintHtml,
} from "../services/saleAnalyticsOutput";
import {
  captureSaleSummaryChart,
  printSaleSummaryDocument,
} from "../services/printSaleSummaryDocument";
import { saleSummaryChartConfig } from "../services/saleSummaryChartConfig";
export function useSaleAnalyticsOutput(
  report: Ref<PivotReport | undefined>,
  snapshot: (
    output: "print" | "export",
    signal: AbortSignal,
    currentColumnsOnly?: boolean,
    measures?: PivotMeasure[],
  ) => Promise<PivotReport>,
  chart: Ref<ReturnType<typeof pivotChartView>>,
  prefs: AnalyticsPreferences,
  choices: Ref<SaleSummaryOptions>,
) {
  const { t, locale } = useI18n(),
    store = useAdminStore();
  const printOpen = ref(false),
    outputBusy = ref(false),
    printError = ref(""),
    exportError = ref(""),
    printScope = ref("all");
  const printOptions = reactive<SaleSummaryPrintOptions>({
    header: true,
    filters: true,
    kpis: true,
    chart: true,
    footer: true,
    columns: [],
  });
  const printColumns = computed(() =>
    (report.value?.layout.measures || []).map((key) => ({
      key,
      label: pivotMeasureLabel(t, key),
    })),
  );
  let request: AbortController | undefined;
  onBeforeUnmount(() => request?.abort());
  watch(printOpen, (value) => {
    if (!value) request?.abort();
  });
  watch(
    () => [store.business.id, store.user.id],
    () => {
      request?.abort();
      printOpen.value = false;
      exportError.value = "";
    },
  );
  function showPrint() {
    printOptions.columns = printColumns.value.map((c) => c.key);
    printError.value = "";
    printOpen.value = true;
  }
  function togglePrintColumn(key: string, visible: boolean) {
    printOptions.columns = pivotMeasures.filter((m) =>
      m === key ? visible : printOptions.columns.includes(m),
    );
  }
  async function exportExcel() {
    if (outputBusy.value) return;
    const controller = new AbortController();
    request = controller;
    outputBusy.value = true;
    exportError.value = "";
    try {
      const data = await snapshot("export", controller.signal);
      const blob = await saleAnalyticsExcel(data, t, locale.value);
      controller.signal.throwIfAborted();
      const url = URL.createObjectURL(blob),
        a = document.createElement("a");
      a.href = url;
      a.download = `Sale Analytics ${data.meta.filters.from} to ${data.meta.filters.to}.xlsx`;
      a.click();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
    } catch (cause) {
      if (!controller.signal.aborted)
        exportError.value =
          cause instanceof Error ? cause.message : t("saleSummary.loadFailed");
    } finally {
      outputBusy.value = false;
    }
  }
  async function printReport() {
    if (outputBusy.value || !printOptions.columns.length) return;
    const controller = new AbortController();
    request = controller;
    outputBusy.value = true;
    printError.value = "";
    const config = { ...printOptions, columns: [...printOptions.columns] },
      view = JSON.parse(JSON.stringify(chart.value)) as typeof chart.value;
    try {
      const data = await snapshot(
        "print",
        controller.signal,
        printScope.value === "window",
        config.columns as PivotMeasure[],
      );
      const f = data.meta.filters,
        look = choices.value;
      const lists: Record<string, { id: string; name: string | null }[]> = {
        branch_id: look.branches,
        profile_id: look.profiles,
        customer_id: look.customers,
        revenue_group: look.revenue_groups,
        sale_type: look.sale_types,
        payment_type_id: look.payment_types,
        working_day_id: look.working_days.map((row) => ({
          ...row,
          name: formatSaleSummaryDatedName(row.name),
        })),
        shift_id: look.cashier_shifts.map((row) => ({
          ...row,
          name: formatSaleSummaryDatedName(row.name),
        })),
        table_group_id: look.table_groups,
        table_id: look.tables.map((r) => ({
          id: r.id,
          name: r.label || r.code,
        })),
      };
      const date = `${formatBusinessDate(f.from)} - ${formatBusinessDate(f.to)}`;
      const filters = [
        ...(config.header
          ? []
          : [{ label: t("saleSummary.groups.date"), value: date }]),
        ...Object.entries(f)
          .filter(
            ([k, v]) =>
              !["from", "to"].includes(k) &&
              v &&
              (k !== "reversals" || v !== "include"),
          )
          .map(([k, v]) => ({
            label: t("saleSummary." + k),
            value:
              lists[k]?.find((r) => r.id === v)?.name ||
              (k === "reversals" ? t("saleSummary." + v) : v),
          })),
      ];
      const format = (n: number) =>
        pivotValue(
          { [prefs.chartMeasure]: n } as any,
          prefs.chartMeasure,
          data.meta.currency,
          locale.value,
        );
      const chartConfig = {
        ...saleSummaryChartConfig(
          [prefs.chartMeasure],
          () => pivotMeasureLabel(t, prefs.chartMeasure),
          format,
          format,
          { money: "", number: "" },
        ),
        y: view.series.map((s) => s.key),
        y2: undefined,
        seriesConfig: Object.fromEntries(
          view.series.map((s) => [
            s.key,
            { label: s.label, color: s.color, format },
          ]),
        ),
      };
      const chartImage =
        config.chart && view.rows.length
          ? await captureSaleSummaryChart(
              view.rows,
              prefs.chartType,
              prefs.chartShowValues,
              chartConfig,
              controller.signal,
            )
          : undefined;
      const content = {
        title: t("saleAnalytics.title"),
        locale: locale.value,
        period: `${t("saleSummary.groups.date")}: ${date}`,
        group: `${data.layout.rows.map((d) => pivotDimensionLabel(t, d)).join(" › ")} × ${data.layout.columns.map((d) => pivotDimensionLabel(t, d)).join(" › ")}`,
        filters,
        kpis: pivotMeasures.map((m) => ({
          label: t("saleSummary.kpis." + m),
          value: pivotValue(data.summary, m, data.meta.currency, locale.value),
        })),
        chartTitle:
          t("saleAnalytics.chartTitle") +
          " · " +
          pivotMeasureLabel(t, prefs.chartMeasure),
        chartImage,
        chartLegend: view.series.map((s) => ({
          label: s.label,
          color: s.color,
        })),
        columns: [],
        rows: [],
        totals: {},
        empty: t("saleSummary.empty"),
        footer: {
          businessCode: {
            label: t("saleSummary.print.businessCode"),
            value: store.business.slug || store.business.id || "—",
          },
          pageLabel: t("saleSummary.print.pageLabel"),
          printed: t("saleSummary.print.printedDateBy", {
            date: new Intl.DateTimeFormat("en-GB", {
              timeZone: data.meta.timezone,
              day: "2-digit",
              month: "2-digit",
              year: "numeric",
              hour: "2-digit",
              minute: "2-digit",
              hourCycle: "h23",
            })
              .format(new Date())
              .replace(",", ""),
            printed_by:
              store.supportSession?.actorEmail ||
              store.user.displayName ||
              store.user.email ||
              "—",
          }),
        },
      };
      await printSaleSummaryDocument(
        saleAnalyticsPrintHtml(data, content, config, t, locale.value),
        content.title,
        controller.signal,
      );
      printOpen.value = false;
    } catch (cause) {
      if (!controller.signal.aborted)
        printError.value =
          cause instanceof Error
            ? cause.message
            : t("saleSummary.print.failed");
    } finally {
      outputBusy.value = false;
    }
  }
  return {
    printOpen,
    printBusy: outputBusy,
    outputBusy,
    printError,
    exportError,
    printOptions,
    printColumns,
    printScope,
    showPrint,
    togglePrintColumn,
    printReport,
    exportExcel,
    restorePrintFocus: () =>
      document.getElementById("sale-analytics-print")?.focus(),
  };
}
