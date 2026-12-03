import { computed, onBeforeUnmount, ref, watch, type Ref } from "vue";
import { useI18n } from "vue-i18n";
import type { CashierShiftOverview } from "../../../../../../shared/cashierShiftOverview";
import { useAdminStore } from "../../../stores/admin";
import { downloadBlob } from "../../../utils/downloadBlob";
import { saleReferenceLabel } from "../../../utils/saleReference";
import {
  createTableExport,
  type TableExportFormat,
} from "../../../utils/tableExport";
import {
  cashierShiftOverviewExport,
  type OverviewExportFilter,
} from "../utils/cashierShiftOverviewExport";

export function useCashierShiftOverviewExport(options: {
  report: Ref<CashierShiftOverview | undefined>;
  available: () => boolean;
  contextKey: () => string;
  filters: () => OverviewExportFilter[];
}) {
  const { t, locale } = useI18n();
  const store = useAdminStore();
  const exporting = ref(false),
    exportError = ref("");
  let generation = 0,
    lastFormat: TableExportFormat = "xlsx";
  const context = () =>
    JSON.stringify([
      store.business.id,
      store.user.id,
      locale.value,
      options.contextKey(),
    ]);
  function cancel() {
    generation++;
    exporting.value = false;
    exportError.value = "";
  }
  watch(context, cancel, { flush: "sync" });
  onBeforeUnmount(cancel);

  async function exportData(format: TableExportFormat) {
    if (exporting.value || !options.available() || !options.report.value)
      return;
    const token = ++generation,
      identity = context();
    lastFormat = format;
    exporting.value = true;
    exportError.value = "";
    try {
      // Refreshes may replace the source while Excel is being built. Export this snapshot only.
      const snapshot = JSON.parse(
        JSON.stringify(options.report.value),
      ) as CashierShiftOverview;
      const { headers, rows } = cashierShiftOverviewExport(
        snapshot,
        t,
        options.filters(),
      );
      const blob = await createTableExport(format, headers, rows);
      if (token !== generation || identity !== context()) return;
      const reference = saleReferenceLabel(snapshot.record).replace(
        /[^\p{L}\p{N}._-]+/gu,
        "-",
      );
      downloadBlob(
        blob,
        `cashier-shift-overview-${reference}-${snapshot.record.business_date}.${format}`,
      );
    } catch {
      if (token === generation && identity === context())
        exportError.value = t("saleSummary.exportFailed");
    } finally {
      if (token === generation) exporting.value = false;
    }
  }
  const exportActions = computed(() => [
    {
      label: t("saleSummary.exportExcel"),
      icon: "lucide-file-spreadsheet",
      disabled: !options.available() || exporting.value,
      onClick: () => exportData("xlsx"),
    },
    {
      label: t("salesDashboard.export"),
      icon: "lucide-file-text",
      disabled: !options.available() || exporting.value,
      onClick: () => exportData("csv"),
    },
  ]);
  return {
    exporting,
    exportError,
    exportActions,
    retryExport: () => exportData(lastFormat),
  };
}
