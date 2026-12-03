import type { SaleReportKind } from "../../../../../../../shared/saleReports";
import type { SaleReport as SaleSummaryReport } from "../../../../../../../shared/saleReports";
import { computed, onBeforeUnmount, ref, type Ref } from "vue";
import { useI18n } from "vue-i18n";
import { toast } from "frappe-ui";

import { useAdminStore } from "../../../../stores/admin";
import { downloadBlob } from "../../../../utils/downloadBlob";
import { saleSummaryApi } from "../services/saleSummaryApi";
import { saleSummaryExcel } from "../services/saleSummaryExcel";

export function useSaleSummaryExport(
  report: Ref<SaleSummaryReport | undefined>,
  kind: SaleReportKind = "sale-summary",
) {
  const { t } = useI18n();
  const store = useAdminStore();
  const exporting = ref(false),
    exportError = ref("");
  let request: AbortController | undefined;
  async function exportExcel() {
    const source = report.value;
    if (!source || exporting.value) return;
    const controller = new AbortController();
    request = controller;
    exporting.value = true;
    exportError.value = "";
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
          output: "export",
        },
        controller.signal,
      );
      controller.signal.throwIfAborted();
      const blob = await saleSummaryExcel(snapshot, t);
      controller.signal.throwIfAborted();
      downloadBlob(
        blob,
        `${kind}-${snapshot.meta.group_by}-${snapshot.meta.filters.from}-${snapshot.meta.filters.to}.xlsx`,
      );
      toast.success(t("saleSummary.exported"));
    } catch (cause) {
      if (!controller.signal.aborted)
        exportError.value =
          cause instanceof Error
            ? cause.message
            : t("saleSummary.exportFailed");
    } finally {
      if (request === controller) exporting.value = false;
    }
  }
  onBeforeUnmount(() => request?.abort());
  const exportActions = computed(() => [
    {
      label: t("saleSummary.exportExcel"),
      icon: "lucide-file-spreadsheet",
      onClick: exportExcel,
    },
  ]);
  return { exporting, exportError, exportExcel, exportActions };
}
