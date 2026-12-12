import { computed, onBeforeUnmount, reactive, ref, watch, type Ref } from "vue";
import { toast } from "frappe-ui";
import { useI18n } from "vue-i18n";
import type {
  PayrollBranch,
  PayrollCurrency,
} from "../../../../../../../shared/employeePayroll";
import type {
  PayrollSummaryMetric,
  PayrollSummaryResult,
  PayrollSummaryRow,
} from "../../../../../../../shared/payrollSummaryReport";
import type { SaleSummaryChartType } from "../../../../../../../shared/saleSummaryChart";
import type { SaleReportColumn } from "../../../../../../../shared/saleReports";
import { useAdminStore } from "../../../../stores/admin";
import { normalizeCurrency } from "../../../../utils/currency";
import { downloadBlob } from "../../../../utils/downloadBlob";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../../../utils/salesTable";
import { createTableExport } from "../../../../utils/tableExport";
import {
  captureSaleSummaryChart,
  printSaleSummaryDocument,
} from "../../../reports/sale_reports/services/printSaleSummaryDocument";
import {
  saleSummaryPrintHtml,
  type SaleSummaryPrintOptions,
} from "../../../reports/sale_reports/services/saleSummaryPrintHtml";
import type { reportChartConfig } from "../../../reports/sale_reports/services/saleSummaryChartConfig";
import { payrollStatusLabels } from "../../payrollPresentation";
import {
  payrollSummaryCell,
  payrollSummaryChartCurrency,
  payrollSummaryChartRows,
  payrollSummaryColors,
  payrollSummaryColumnValue,
  payrollSummaryTotals,
} from "../payrollSummaryPresentation";

export function usePayrollSummaryOutput(config: {
  report: Ref<PayrollSummaryResult | undefined>;
  allColumns: Ref<SaleReportColumn[]>;
  visibleColumns: Ref<SaleReportColumn[]>;
  branches: Ref<PayrollBranch[]>;
  chartType: Ref<SaleSummaryChartType>;
  chartShowValues: Ref<boolean>;
  chartMetrics: Ref<PayrollSummaryMetric[]>;
  chartConfigFor: (
    keys: PayrollSummaryMetric[],
    currency: PayrollCurrency,
  ) => ReturnType<typeof reportChartConfig<PayrollSummaryMetric>>;
  number: (value: number) => string;
  kpis: (source: PayrollSummaryResult) => { label: string; value: string }[];
  columnLabel: (
    key: string,
    dimension?: PayrollSummaryResult["group"],
  ) => string;
  fetchAll: (
    source: PayrollSummaryResult,
    mode: "export" | "print",
    signal: AbortSignal,
    columns: string[],
  ) => Promise<PayrollSummaryResult>;
}) {
  const { t, locale } = useI18n();
  const store = useAdminStore();
  const { report, columnLabel, fetchAll } = config;
  const exporting = ref(false);
  const exportError = ref("");
  const printOpen = ref(false);
  const printBusy = ref(false);
  const printError = ref("");
  const printOptions = reactive<SaleSummaryPrintOptions>({
    header: true,
    filters: true,
    kpis: true,
    chart: true,
    footer: true,
    columns: [],
  });
  const printColumns = computed(() =>
    config.allColumns.value.map(({ key }) => ({
      key,
      label: columnLabel(key),
    })),
  );
  let excelRequest: AbortController | undefined;
  let printRequest: AbortController | undefined;
  let lastViewColumns: string | undefined;

  function complete(source: PayrollSummaryResult) {
    if (source.rows.length !== source.pagination.total)
      throw Error(t("saleSummary.print.incomplete"));
    return source;
  }
  function totals(source: PayrollSummaryResult) {
    return payrollSummaryTotals(source, t("saleSummary.allResults"));
  }
  async function exportExcel() {
    if (!report.value || exporting.value) return;
    const controller = new AbortController();
    const columns = config.visibleColumns.value;
    excelRequest = controller;
    exporting.value = true;
    exportError.value = "";
    try {
      const source = complete(
        await fetchAll(
          report.value,
          "export",
          controller.signal,
          columns.map(({ key }) => key),
        ),
      );
      controller.signal.throwIfAborted();
      const singleCurrency =
        source.totals.length <= 1
          ? payrollSummaryChartCurrency(
              source,
              normalizeCurrency(store.business.currency),
            )
          : undefined;
      const rows = [...source.rows, ...totals(source)].map((row) =>
        columns.map(({ key, format }) => {
          if (format === "number" || (format === "money" && singleCurrency)) {
            const value = payrollSummaryColumnValue(row, key);
            if (value === undefined) return "";
            return format === "money" && row.currency === "USD"
              ? value / 100
              : value;
          }
          return payrollSummaryCell(row, key, source.group, config.number);
        }),
      );
      const blob = await createTableExport(
        "xlsx",
        columns.map(({ key, format }) =>
          format === "money" && singleCurrency
            ? `${columnLabel(key, source.group)} (${singleCurrency})`
            : columnLabel(key, source.group),
        ),
        rows,
        [],
        "Payroll Summary",
      );
      controller.signal.throwIfAborted();
      downloadBlob(
        blob,
        `payroll-summary-${source.group}-${source.filters.from}-${source.filters.to}.xlsx`,
      );
      toast.success(t("saleSummary.exported"));
    } catch (cause) {
      if (!controller.signal.aborted)
        exportError.value =
          cause instanceof Error
            ? cause.message
            : t("saleSummary.exportFailed");
    } finally {
      exporting.value = false;
    }
  }
  function showPrint() {
    if (!report.value) return;
    const keys = config.visibleColumns.value.map(({ key }) => key);
    const view = keys.join("\0");
    if (view !== lastViewColumns) printOptions.columns = keys;
    else
      printOptions.columns = printOptions.columns.filter((key) =>
        config.allColumns.value.some((column) => column.key === key),
      );
    lastViewColumns = view;
    printError.value = "";
    printOpen.value = true;
  }
  function togglePrintColumn(key: string, visible: boolean) {
    printOptions.columns = visible
      ? [...new Set([...printOptions.columns, key])]
      : printOptions.columns.filter((value) => value !== key);
  }
  function restorePrintFocus() {
    document.getElementById("payroll-summary-print-trigger")?.focus();
  }
  async function printReport() {
    if (!report.value || printBusy.value || !printOptions.columns.length)
      return;
    const current = report.value;
    const options = { ...printOptions, columns: [...printOptions.columns] };
    const selectedColumns = config.allColumns.value.filter(({ key }) =>
      options.columns.includes(key),
    );
    const type = config.chartType.value;
    const showValues = config.chartShowValues.value;
    const keys = [...config.chartMetrics.value];
    const controller = new AbortController();
    printRequest = controller;
    printBusy.value = true;
    printError.value = "";
    try {
      const source = complete(
        await fetchAll(current, "print", controller.signal, options.columns),
      );
      controller.signal.throwIfAborted();
      const { filters } = source;
      const currency = payrollSummaryChartCurrency(
        source,
        normalizeCurrency(store.business.currency),
      );
      const range = t("saleSummary.scope", {
        from: formatBusinessDate(filters.from),
        to: formatBusinessDate(filters.to),
      });
      const chartImage =
        options.chart && keys.length
          ? await captureSaleSummaryChart(
              payrollSummaryChartRows(source, currency),
              type,
              showValues,
              config.chartConfigFor(keys, currency),
              controller.signal,
            )
          : undefined;
      const columns = selectedColumns.map(({ key, format }) => ({
        key,
        label: columnLabel(key, source.group),
        numeric: format === "money" || format === "number",
      }));
      const cells = (row: PayrollSummaryRow) =>
        Object.fromEntries(
          columns.map(({ key }) => [
            key,
            payrollSummaryCell(row, key, source.group, config.number),
          ]),
        );
      const title = t("payrollSummary.title");
      const printFilters = [
        ...(options.header
          ? []
          : [{ label: t("saleSummary.chartPeriod"), value: range }]),
        {
          label: t("saleSummary.branch_id"),
          value:
            config.branches.value.find(({ id }) => id === filters.branchId)
              ?.name || t("payroll.allBranches"),
        },
        {
          label: t("payrollSummary.status"),
          value: filters.status
            ? t(payrollStatusLabels[filters.status])
            : t("payrollSummary.allStatuses"),
        },
      ];
      if (filters.employee)
        printFilters.push({
          label: t("payrollSummary.employee"),
          value: filters.employee,
        });
      const html = saleSummaryPrintHtml(
        {
          title,
          locale: locale.value,
          period: range,
          group: columnLabel("label", source.group),
          filters: printFilters,
          kpis: config.kpis(source),
          chartTitle: `${t("payrollSummary.trend")} · ${currency}`,
          chartImage,
          chartLegend: keys.map((key) => ({
            label: columnLabel(key, source.group),
            color: payrollSummaryColors[key],
          })),
          columns,
          columnBandSize: 10,
          rows: source.rows.map(cells),
          totals: totals(source).map(cells),
          empty: t("payrollSummary.empty"),
          footer: {
            businessCode: {
              label: t("saleSummary.print.businessCode"),
              value: store.business.slug || store.business.id || "—",
            },
            pageLabel: t("saleSummary.print.pageLabel"),
            printed: t("saleSummary.print.printedDateBy", {
              date: formatSaleTimestamp(
                new Date().toISOString(),
                source.timezone,
              ),
              printed_by:
                store.supportSession?.actorEmail ||
                store.user.displayName ||
                store.user.email ||
                "—",
            }),
          },
        },
        options,
      );
      await printSaleSummaryDocument(html, title, controller.signal);
      printOpen.value = false;
    } catch (cause) {
      if (!controller.signal.aborted)
        printError.value =
          cause instanceof Error
            ? cause.message
            : t("saleSummary.print.failed");
    } finally {
      printBusy.value = false;
    }
  }
  watch(printOpen, (open) => {
    if (!open) printRequest?.abort();
  });
  onBeforeUnmount(() => {
    excelRequest?.abort();
    printRequest?.abort();
  });
  return {
    exporting,
    exportError,
    exportExcel,
    printOpen,
    printBusy,
    printError,
    printOptions,
    printColumns,
    showPrint,
    togglePrintColumn,
    printReport,
    restorePrintFocus,
  };
}
