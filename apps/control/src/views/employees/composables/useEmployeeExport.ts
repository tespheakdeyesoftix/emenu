import { onScopeDispose, ref, type Ref } from "vue";
import { useI18n } from "vue-i18n";
import { toast } from "frappe-ui";
import type { EmployeeListRow } from "../../../../../../shared/employees";
import { collectListExportRows } from "../../../utils/collectListExportRows";
import { downloadBlob } from "../../../utils/downloadBlob";
import {
  createTableExport,
  type TableExportFormat,
} from "../../../utils/tableExport";
import { employeeError, useEmployeeClient } from "./employeeClient";
import {
  defaultEmployeeColumns,
  selectedEmployeeColumns,
  type EmployeeColumnKey,
} from "../employeeListOptions";

type ExportContext = {
  query: string;
  page: number;
  total: number;
  pageCount: number;
};
const changed = "EMPLOYEE_EXPORT_CHANGED";

export function useEmployeeExport(
  visibleColumns: Ref<EmployeeColumnKey[]>,
  value: (row: EmployeeListRow, key: EmployeeColumnKey) => string,
) {
  const { t, locale } = useI18n();
  const client = useEmployeeClient();
  const context = ref<ExportContext>();
  const format = ref<TableExportFormat>("xlsx");
  const scope = ref<"page" | "all">("page");
  const columns = ref<EmployeeColumnKey[]>([...defaultEmployeeColumns]);
  const exporting = ref(false);
  const progress = ref(0);
  const error = ref("");
  let request: AbortController | undefined;

  function open(snapshot: ExportContext) {
    columns.value = [...visibleColumns.value];
    context.value = snapshot;
    progress.value = 0;
    error.value = "";
  }

  function close() {
    request?.abort();
    context.value = undefined;
    exporting.value = false;
  }

  async function download() {
    const current = context.value;
    if (!current || exporting.value || !columns.value.length) return;
    const controller = new AbortController();
    const selected = selectedEmployeeColumns(columns.value);
    const exportScope = scope.value;
    const exportFormat = format.value;
    request = controller;
    exporting.value = true;
    error.value = "";
    progress.value = 0;
    try {
      const query = new URLSearchParams(current.query);
      const fetchPage = async (page: number) => {
        query.set("page", String(page));
        const result = await client.directory(query, controller.signal);
        return {
          rows: result.employees,
          page: result.page,
          total: result.total,
          hasMore: result.hasMore,
        };
      };
      let rows: EmployeeListRow[];
      if (exportScope === "page") {
        const result = await fetchPage(current.page);
        if (
          result.total !== current.total ||
          result.rows.length !== current.pageCount
        )
          throw new Error(changed);
        rows = result.rows;
      } else {
        query.set("page_size", "100");
        rows = await collectListExportRows(
          fetchPage,
          controller.signal,
          (count) => {
            progress.value = count;
          },
          changed,
          current.total,
        );
      }
      progress.value = rows.length;
      const file = await createTableExport(
        exportFormat,
        selected.map((column) => t(column.label)),
        rows.map((row) => selected.map((column) => value(row, column.key))),
        [],
        "Employees",
      );
      controller.signal.throwIfAborted();
      const date = new Intl.DateTimeFormat("en-GB", {
        timeZone: client.store.business.timezone || "UTC",
        day: "2-digit",
        month: "2-digit",
        year: "numeric",
      })
        .format(new Date())
        .replaceAll("/", "-");
      downloadBlob(
        file,
        `employees-${date}-${exportScope === "page" ? `page-${current.page}` : "filtered"}.${exportFormat}`,
      );
      close();
      toast.success(t("employee.exported", { count: rows.length }));
    } catch (cause) {
      if (controller.signal.aborted) return;
      const code = cause instanceof Error && cause.message;
      error.value =
        code === changed
          ? t("employee.exportChanged")
          : code === "EXCEL_ROW_LIMIT"
            ? t("sales.excelLimit")
            : employeeError(cause, t("employee.exportFailed"), locale.value);
    } finally {
      if (request === controller) exporting.value = false;
    }
  }

  onScopeDispose(() => request?.abort());
  return {
    context,
    format,
    scope,
    columns,
    exporting,
    progress,
    error,
    open,
    close,
    download,
  };
}
