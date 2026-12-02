import { onBeforeUnmount, ref, type Ref } from "vue";
import { useI18n } from "vue-i18n";
import { toast } from "frappe-ui";
import { useAdminStore } from "../../../stores/admin";
import { downloadBlob } from "../../../utils/downloadBlob";
import {
  collectSaleExportRows,
  defaultSaleColumns,
  orderedSaleColumns,
  saleColumnValue,
  type SaleColumnKey,
  type SaleRow,
} from "../../../utils/salesTable";
import {
  createTableExport,
  type TableExportFormat,
} from "../../../utils/tableExport";

type SalesExportSource = {
  sales: Readonly<Ref<SaleRow[]>>;
  total: Readonly<Ref<number>>;
  page: Readonly<Ref<number>>;
  loading: Readonly<Ref<boolean>>;
  error: Readonly<Ref<string>>;
  viewQuery: Readonly<Ref<string>>;
  searchPending: Readonly<Ref<boolean>>;
  visibleColumns: Readonly<Ref<SaleColumnKey[]>>;
};

export function useSalesExport(source: SalesExportSource) {
  const { t } = useI18n();
  const store = useAdminStore();
  const {
    sales,
    total,
    page,
    loading,
    error,
    viewQuery,
    searchPending,
    visibleColumns,
  } = source;

  const exportOpen = ref(false);
  const exporting = ref(false);
  const exportFormat = ref<TableExportFormat>("xlsx");
  const exportScope = ref("page");
  const exportColumns = ref<SaleColumnKey[]>([...defaultSaleColumns]);
  const exportContext = ref<{
    rows: SaleRow[];
    total: number;
    query: string;
    page: number;
  }>({ rows: [], total: 0, query: "", page: 1 });
  const exportProgress = ref(0);
  const exportError = ref("");
  let exportRequest: AbortController | undefined;
  function openExport() {
    if (
      loading.value ||
      searchPending.value ||
      error.value ||
      !sales.value.length
    )
      return;
    exportContext.value = {
      rows: [...sales.value],
      total: total.value,
      query: viewQuery.value,
      page: page.value,
    };
    exportColumns.value = [...visibleColumns.value];
    exportProgress.value = 0;
    exportError.value = "";
    exportOpen.value = true;
  }
  function closeExport() {
    exportRequest?.abort();
    exportOpen.value = false;
    exporting.value = false;
  }
  async function exportSales() {
    if (exporting.value || !exportColumns.value.length) return;
    const controller = new AbortController();
    exportRequest = controller;
    exporting.value = true;
    exportError.value = "";
    exportProgress.value = 0;
    const selected = orderedSaleColumns(exportColumns.value);
    try {
      const rows =
        exportScope.value === "page"
          ? exportContext.value.rows
          : await collectSaleExportRows(
              async (nextPage) => {
                const query = new URLSearchParams(exportContext.value.query);
                query.set("page", String(nextPage));
                query.set("page_size", "100");
                return await store.request("/api/admin/pos/sales?" + query, {
                  signal: controller.signal,
                });
              },
              controller.signal,
              (count) => {
                exportProgress.value = count;
              },
            );
      exportProgress.value = rows.length;
      const cells = rows.map((row) =>
        selected.map((column) =>
          saleColumnValue(row, column.key, t, store.business.timezone),
        ),
      );
      const blob = await createTableExport(
        exportFormat.value,
        selected.map((column) => t(column.label)),
        cells,
      );
      controller.signal.throwIfAborted();
      const date = new Intl.DateTimeFormat("sv-SE", {
        timeZone: store.business.timezone,
        year: "numeric",
        month: "2-digit",
        day: "2-digit",
      }).format(new Date());
      downloadBlob(
        blob,
        "sales-" +
          date +
          "-" +
          (exportScope.value === "page"
            ? "page-" + exportContext.value.page
            : "filtered") +
          "." +
          exportFormat.value,
      );
      exportOpen.value = false;
      toast.success(t("sales.exported", { count: rows.length }));
    } catch (cause) {
      if (!controller.signal.aborted)
        exportError.value =
          cause instanceof Error && cause.message === "SALES_EXPORT_CHANGED"
            ? t("sales.exportChanged")
            : cause instanceof Error && cause.message === "EXCEL_ROW_LIMIT"
              ? t("sales.excelLimit")
              : cause instanceof Error
                ? cause.message
                : t("sales.exportFailed");
    } finally {
      if (exportRequest === controller) exporting.value = false;
    }
  }

  onBeforeUnmount(() => {
    exportRequest?.abort();
  });

  return {
    exportOpen,
    exporting,
    exportFormat,
    exportScope,
    exportColumns,
    exportContext,
    exportProgress,
    exportError,
    openExport,
    closeExport,
    exportSales,
  };
}
