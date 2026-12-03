import {
  saleReportMetricKeys,
  type SaleReportKind,
} from "../../../../../../../shared/saleReports";
import {
  reportText,
  reportTotalLabel,
  reportColumnLabel,
  reportCell,
  reportChart,
} from "../services/saleReportPresentation";
import type { SaleReport as SaleSummaryReport } from "../../../../../../../shared/saleReports";
import { computed, onBeforeUnmount, reactive, ref, watch, type Ref } from "vue";
import { useI18n } from "vue-i18n";
import type { SaleSummaryOptions } from "../../../../../../../shared/saleSummaryReport";
import {
  type SaleSummaryChartType,
  type SaleSummaryChartMetric,
} from "../../../../../../../shared/saleSummaryChart";
import {
  saleSummaryChartConfig,
  saleSummaryChartColors,
} from "../services/saleSummaryChartConfig";
import { useAdminStore } from "../../../../stores/admin";
import { formatPosAmount } from "../../../../utils/currency";
import { formatBusinessDate } from "../../../../utils/salesTable";
import { saleSummaryApi } from "../services/saleSummaryApi";
import { formatSaleSummaryDatedName } from "../services/saleSummaryFormatting";
import {
  saleSummaryPrintHtml,
  type SaleSummaryPrintOptions,
} from "../services/saleSummaryPrintHtml";
import {
  captureSaleSummaryChart,
  printSaleSummaryDocument,
} from "../services/printSaleSummaryDocument";

export function useSaleSummaryPrint(
  report: Ref<SaleSummaryReport | undefined>,
  choices: Ref<SaleSummaryOptions>,
  chartType: Ref<SaleSummaryChartType>,
  showValues: Ref<boolean>,
  chartMetrics: Ref<SaleSummaryChartMetric[]>,
  kind: SaleReportKind = "sale-summary",
) {
  const { t, locale } = useI18n();
  const store = useAdminStore();
  const open = ref(false),
    busy = ref(false),
    error = ref("");
  const options = reactive<SaleSummaryPrintOptions>({
    header: true,
    filters: true,
    kpis: true,
    chart: true,
    footer: true,
    columns: [],
  });
  let initialized = false;
  watch(
    () => report.value?.columns.map((column) => column.key).join(","),
    () => {
      initialized = false;
    },
  );
  let request: AbortController | undefined;
  const columns = computed(() =>
    (report.value?.columns || []).map((column) => ({
      key: column.key,
      label: reportColumnLabel(
        t,
        kind,
        report.value!.meta.group_by,
        column.key,
      ),
    })),
  );
  function show() {
    if (!report.value) return;
    if (!initialized) {
      options.columns = columns.value.map((column) => column.key);
      initialized = true;
    }
    error.value = "";
    open.value = true;
  }
  function toggleColumn(key: string, visible: boolean) {
    options.columns = visible
      ? [...new Set([...options.columns, key])]
      : options.columns.filter((value) => value !== key);
  }
  watch(open, (value) => {
    if (!value) request?.abort();
  });
  onBeforeUnmount(() => request?.abort());
  function restoreFocus() {
    document.getElementById("sale-summary-print-trigger")?.focus();
  }
  async function print() {
    const source = report.value;
    if (!source || busy.value || !options.columns.length) return;
    const config = { ...options, columns: [...options.columns] };
    const type = chartType.value,
      labels = showValues.value;
    const selectedMetrics = [...chartMetrics.value];
    const controller = new AbortController();
    request = controller;
    busy.value = true;
    error.value = "";
    try {
      const snapshot = await saleSummaryApi(store.request, kind).report(
        {
          ...source.meta.filters,
          group_by: source.meta.group_by,
          top_limit: source.meta.top_limit,
          view: source.meta.view,
          sort_by: source.sort.by,
          sort_dir: source.sort.direction,
          page: 1,
          page_size: 100,
          output: "print",
        },
        controller.signal,
      );
      controller.signal.throwIfAborted();
      if (snapshot.rows.length !== snapshot.pagination.total)
        throw Error(t("saleSummary.print.incomplete"));
      const money = (value: number) =>
        formatPosAmount(value, snapshot.meta.currency);
      const number = (value: number) =>
        new Intl.NumberFormat(locale.value, {
          maximumFractionDigits: 3,
        }).format(value);
      const value = (
        key: string,
        row: typeof snapshot.summary | SaleSummaryReport["rows"][number],
      ) =>
        key === "label" ? "" : reportCell(snapshot, row, key, t, money, number);
      const filter = snapshot.meta.filters;
      const lookup = choices.value;
      const lists: Record<string, { id: string; name: string }[]> = {
        branch_id: lookup.branches,
        profile_id: lookup.profiles,
        customer_id: lookup.customers,
        table_group_id: lookup.table_groups,
        revenue_group: lookup.revenue_groups,
        sale_type: lookup.sale_types,
        payment_type_id: lookup.payment_types,
        working_day_id: lookup.working_days.map((row) => ({
          ...row,
          name: formatSaleSummaryDatedName(row.name),
        })),
        shift_id: lookup.cashier_shifts.map((row) => ({
          ...row,
          name: formatSaleSummaryDatedName(row.name),
        })),
        table_id: lookup.tables.map((row) => ({
          id: row.id,
          name: [row.branch_name, row.label || row.code]
            .filter(Boolean)
            .join(" · "),
        })),
      };
      const dateRange = `${formatBusinessDate(filter.from)} - ${formatBusinessDate(filter.to)}`;
      const filters = [
        ...(config.header
          ? []
          : [{ label: t("saleSummary.groups.date"), value: dateRange }]),
        ...Object.entries(filter)
          .filter(
            ([key, selected]) =>
              key !== "from" &&
              key !== "to" &&
              selected &&
              (key !== "reversals" || selected !== "include"),
          )
          .map(([key, selected]) => ({
            label: t("saleSummary." + key),
            value:
              key === "reversals"
                ? t("saleSummary." + selected)
                : lists[key]?.find((row) => row.id === selected)?.name ||
                  selected,
          })),
      ];
      const chart = reportChart(snapshot, t);
      const chartImage =
        config.chart &&
        snapshot.meta.view !== "no_sales" &&
        selectedMetrics.length
          ? await captureSaleSummaryChart(
              chart.rows,
              type,
              labels,
              saleSummaryChartConfig(
                selectedMetrics,
                (key) =>
                  reportColumnLabel(t, kind, snapshot.meta.group_by, key),
                money,
                number,
                {
                  money: t("saleSummary.chartAmount"),
                  number: t("saleSummary.chartCount"),
                },
              ),
              controller.signal,
            )
          : undefined;
      const content = {
        title: reportText(t, kind, "title"),
        locale: locale.value,
        period: `${t("saleSummary.groups.date")}: ${dateRange}`,
        group: `${t(kind === "top-sale" ? "saleReports.topViewBy" : "saleSummary.groupBy")}: ${reportColumnLabel(t, kind, snapshot.meta.group_by, "label")}${snapshot.meta.view ? ` · ${t("saleReports.views." + snapshot.meta.view)}` : ""}${snapshot.meta.top_limit ? ` · ${t(snapshot.meta.view === "low" ? "saleReports.lowLimit" : "saleReports.topLimit", { count: snapshot.meta.top_limit })}` : ""}`,
        filters,
        kpis: saleReportMetricKeys(kind, snapshot.meta.view).map((key) => ({
          label: reportColumnLabel(t, kind, snapshot.meta.group_by, key, true),
          value: value(key, snapshot.summary),
        })),
        chartTitle: `${reportText(t, kind, "trend", snapshot.meta)} · ${t("saleSummary.chartIntervals." + chart.interval)}`,
        chartImage,
        chartLegend: selectedMetrics.map((key) => ({
          label: reportColumnLabel(t, kind, snapshot.meta.group_by, key),
          color: saleSummaryChartColors[key],
        })),
        columns: snapshot.columns.map((column) => ({
          key: column.key,
          label: reportColumnLabel(t, kind, snapshot.meta.group_by, column.key),
          numeric: ["number", "money", "percent"].includes(column.format),
        })),
        rows: snapshot.rows.map((row) =>
          Object.fromEntries(
            snapshot.columns.map((column) => [
              column.key,
              reportCell(snapshot, row, column.key, t, money, number),
            ]),
          ),
        ),
        totals: Object.fromEntries(
          snapshot.columns.map((column) => [
            column.key,
            column.key === "label"
              ? reportTotalLabel(t, kind)
              : value(column.key, snapshot.summary),
          ]),
        ),
        empty: t("saleSummary.empty"),
        footer: {
          businessCode: {
            label: t("saleSummary.print.businessCode"),
            value: store.business.slug || store.business.id || "—",
          },
          pageLabel: t("saleSummary.print.pageLabel"),
          printed: t("saleSummary.print.printedDateBy", {
            date: new Intl.DateTimeFormat("en-GB", {
              timeZone: snapshot.meta.timezone,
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
        saleSummaryPrintHtml(content, config),
        content.title,
        controller.signal,
      );
      open.value = false;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error
            ? cause.message
            : t("saleSummary.print.failed");
    } finally {
      busy.value = false;
    }
  }
  return {
    printOpen: open,
    printBusy: busy,
    printError: error,
    printOptions: options,
    printColumns: columns,
    showPrint: show,
    togglePrintColumn: toggleColumn,
    printReport: print,
    restorePrintFocus: restoreFocus,
  };
}
