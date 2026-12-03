import { computed, onBeforeUnmount, ref, shallowRef, watch } from "vue";
import { useI18n } from "vue-i18n";
import type {
  OperationKind,
  OperationSummaryReport,
  OperationReportType,
} from "../../../../../../shared/posOperations";
import { useAdminStore } from "../../../stores/admin";
import { useOperationSummarySections } from "./useOperationSummarySections";
import {
  operationSummaryContent,
  operationSummaryHtml,
  prepareOperationSummaryReceipt,
  type OperationSummaryPaper,
} from "../services/operationSummaryDocument";
import {
  printFontFaces,
  printReportDocument,
} from "../../reports/sale_reports/services/printSaleSummaryDocument";

export function useOperationSummaryPrint(
  props?: Readonly<{ recordId: string; open?: boolean }>,
  config: { basePath?: string; contextKey?: () => string } = {},
) {
  const { t, locale } = useI18n();
  const store = useAdminStore();
  const reportOpen = ref(false);
  const reportLoading = ref(false);
  const printing = ref(false);
  const reportError = ref("");
  const report = shallowRef<OperationSummaryReport | null>(null);
  const paper = ref<OperationSummaryPaper>("a4");
  const reportType = ref<OperationReportType>("sales");
  const sectionControls = useOperationSummarySections(reportType);
  const reportTypeOptions = computed(() => [
    { value: "sales", label: t("operations.report.saleSummary") },
    { value: "transactions", label: t("operations.report.transactions") },
    { value: "products", label: t("operations.report.saleProductSummary") },
    { value: "cash-drawer", label: t("operations.report.cashDrawerSummary") },
  ]);
  const paperOptions = computed(() => [
    { value: "a4", label: t("operations.report.paperA4") },
    { value: "receipt80", label: t("operations.report.paper80mm") },
  ]);
  const target = ref<{ kind: OperationKind; id: string } | null>(null);
  let request: AbortController | undefined;
  let printRequest: AbortController | undefined;
  const content = computed(() =>
    report.value
      ? operationSummaryContent(
          report.value,
          store.business.name,
          locale.value,
          t,
          reportType.value,
        )
      : null,
  );
  const reportHtml = computed(() =>
    content.value
      ? operationSummaryHtml(
          content.value,
          paper.value,
          reportType.value === "sales"
            ? sectionControls.sectionVisibility.value
            : undefined,
        )
      : "",
  );
  const previewHtml = computed(() =>
    reportHtml.value.replace("/*FONT_FACES*/", () => printFontFaces()),
  );
  const reportTitle = computed(() =>
    content.value
      ? content.value.title + " · " + content.value.reference
      : t("operations.report.preview"),
  );

  async function loadReport() {
    request?.abort();
    if (!target.value || !reportOpen.value) return;
    const controller = new AbortController();
    request = controller;
    reportLoading.value = true;
    report.value = null;
    reportError.value = "";
    try {
      const result: OperationSummaryReport = await store.request(
        (config.basePath || "/api/admin/pos") +
          "/" +
          target.value.kind +
          "/" +
          encodeURIComponent(target.value.id) +
          "/summary-report",
        { signal: controller.signal },
      );
      if (!controller.signal.aborted) report.value = result;
    } catch (cause) {
      if (!controller.signal.aborted)
        reportError.value =
          cause instanceof Error ? cause.message : t("selling.loadFailed");
    } finally {
      if (!controller.signal.aborted) reportLoading.value = false;
    }
  }
  function openReport(kind: OperationKind, id: string) {
    sectionControls.restoreSections();
    printRequest?.abort();
    printing.value = false;
    target.value = { kind, id };
    reportOpen.value = true;
    void loadReport();
  }
  function closeReport() {
    request?.abort();
    printRequest?.abort();
    reportOpen.value = false;
    reportLoading.value = false;
    printing.value = false;
    report.value = null;
    reportError.value = "";
  }
  async function printReport() {
    if (!report.value || printing.value) return;
    printRequest?.abort();
    const controller = new AbortController();
    printRequest = controller;
    printing.value = true;
    reportError.value = "";
    const receipt = paper.value === "receipt80";
    try {
      await printReportDocument(
        reportHtml.value,
        reportTitle.value,
        controller.signal,
        {
          width: receipt ? (80 * 96) / 25.4 : 794,
          paginate: receipt ? prepareOperationSummaryReceipt : undefined,
        },
      );
    } catch (cause) {
      if (!controller.signal.aborted)
        reportError.value =
          cause instanceof Error
            ? cause.message
            : t("operations.report.printFailed");
    } finally {
      if (!controller.signal.aborted) printing.value = false;
    }
  }
  if (props) watch(() => [props.recordId, props.open], closeReport);
  if (config.contextKey) watch(config.contextKey, closeReport);
  watch([() => store.business.id, () => store.user.id], closeReport);
  onBeforeUnmount(closeReport);
  return {
    sectionOptions: sectionControls.sectionOptions,
    toggleSection: sectionControls.toggleSection,
    reportOpen,
    paper,
    paperOptions,
    reportType,
    reportTypeOptions,
    reportLoading,
    reportError,
    printing,
    reportTitle,
    report,
    previewHtml,
    openReport,
    closeReport,
    loadReport,
    printReport,
  };
}
