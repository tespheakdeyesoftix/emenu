import { computed, onBeforeUnmount, reactive, ref, watch, type Ref } from "vue";
import { toast } from "frappe-ui";
import { useI18n } from "vue-i18n";
import type { PayrollBranch } from "../../../../../../../shared/employeePayroll";
import type {
  EmployeeCommissionMetric,
  EmployeeCommissionReport,
  EmployeeCommissionRow,
} from "../../../../../../../shared/employeeCommissionSummary";
import type { SaleSummaryChartType } from "../../../../../../../shared/saleSummaryChart";
import { useAdminStore } from "../../../../stores/admin";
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
import {
  employeeCommissionColors,
  employeeCommissionColumns,
} from "../employeeCommissionPresentation";

export function useEmployeeCommissionOutput(config: {
  report: Ref<EmployeeCommissionReport | undefined>;
  rows: Ref<EmployeeCommissionRow[]>;
  totals: Ref<EmployeeCommissionRow[]>;
  branches: Ref<PayrollBranch[]>;
  metrics: Ref<{ label: string; value: string }[]>;
  visibleKeys: Ref<string[]>;
  columnLabel: (key: string) => string;
  cell: (row: EmployeeCommissionRow, key: string) => string;
  chartRows: Ref<{ label: string }[]>;
  chartKeys: Ref<EmployeeCommissionMetric[]>;
  chartType: Ref<SaleSummaryChartType>;
  chartShowValues: Ref<boolean>;
  chartConfig: Ref<
    ReturnType<typeof reportChartConfig<EmployeeCommissionMetric>>
  >;
}) {
  const store = useAdminStore();
  const { t, locale } = useI18n();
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
    employeeCommissionColumns.map(({ key }) => ({
      key,
      label: config.columnLabel(key),
    })),
  );
  let disposed = false;
  let printRequest: AbortController | undefined;
  let lastVisible = "";

  async function exportExcel() {
    const source = config.report.value;
    if (!source || exporting.value) return;
    exporting.value = true;
    exportError.value = "";
    try {
      const columns = employeeCommissionColumns.filter(({ key }) =>
        config.visibleKeys.value.includes(key),
      );
      const rows = [...config.rows.value, ...config.totals.value].map((row) =>
        columns.map(({ key, format }) => {
          if (format === "text") return config.cell(row, key);
          const value = row[key as EmployeeCommissionMetric];
          if (key === "minutes") return value / 60;
          return format === "money" && source.currency === "USD"
            ? value / 100
            : value;
        }),
      );
      const headers = columns.map(
        ({ key, format }) =>
          config.columnLabel(key) +
          (format === "money" ? ` (${source.currency})` : ""),
      );
      const blob = await createTableExport(
        "xlsx",
        headers,
        rows,
        [],
        "Employee Commission",
      );
      if (disposed) return;
      downloadBlob(
        blob,
        `employee-commission-${source.filters.from}-${source.filters.to}.xlsx`,
      );
      toast.success(t("saleSummary.exported"));
    } catch (cause) {
      if (!disposed)
        exportError.value =
          cause instanceof Error
            ? cause.message
            : t("saleSummary.exportFailed");
    } finally {
      exporting.value = false;
    }
  }
  function showPrint() {
    if (!config.report.value) return;
    const view = config.visibleKeys.value.join(",");
    if (view !== lastVisible)
      printOptions.columns = [...config.visibleKeys.value];
    lastVisible = view;
    printError.value = "";
    printOpen.value = true;
  }
  function togglePrintColumn(key: string, checked: boolean) {
    printOptions.columns = checked
      ? [...new Set([...printOptions.columns, key])]
      : printOptions.columns.filter((value) => value !== key);
  }
  async function printReport() {
    const source = config.report.value;
    if (!source || printBusy.value || !printOptions.columns.length) return;
    const controller = new AbortController();
    printRequest = controller;
    printBusy.value = true;
    printError.value = "";
    const options = { ...printOptions, columns: [...printOptions.columns] };
    const keys = [...config.chartKeys.value];
    const columns = employeeCommissionColumns
      .filter(({ key }) => options.columns.includes(key))
      .map(({ key, format }) => ({
        key,
        label: config.columnLabel(key),
        numeric: format !== "text",
      }));
    const cells = (row: EmployeeCommissionRow) =>
      Object.fromEntries(
        columns.map(({ key }) => [key, config.cell(row, key)]),
      );
    const rows = config.rows.value.map(cells);
    const totals = config.totals.value.map(cells);
    const title = t("employeeCommission.title");
    const period = t("saleSummary.scope", {
      from: formatBusinessDate(source.filters.from),
      to: formatBusinessDate(source.filters.to),
    });
    const metrics = config.metrics.value;
    try {
      const chartImage =
        options.chart && keys.length
          ? await captureSaleSummaryChart(
              config.chartRows.value,
              config.chartType.value,
              config.chartShowValues.value,
              config.chartConfig.value,
              controller.signal,
            )
          : undefined;
      const branch =
        config.branches.value.find(({ id }) => id === source.filters.branchId)
          ?.name || t("payroll.allBranches");
      const html = saleSummaryPrintHtml(
        {
          title,
          locale: locale.value,
          period,
          group: t("employeeCommission.employee"),
          filters: [
            ...(options.header
              ? []
              : [{ label: t("saleSummary.chartPeriod"), value: period }]),
            { label: t("saleSummary.branch_id"), value: branch },
          ],
          kpis: metrics,
          chartTitle: t("employeeCommission.trend"),
          chartImage,
          chartLegend: keys.map((key) => ({
            label: config.columnLabel(key),
            color: employeeCommissionColors[key],
          })),
          columns,
          columnBandSize: 10,
          rows,
          totals,
          empty: t("employeeCommission.empty"),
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
    disposed = true;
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
  };
}
