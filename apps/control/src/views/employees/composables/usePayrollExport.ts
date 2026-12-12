import { ref } from "vue";
import { useI18n } from "vue-i18n";
import type { PayrollRunDetail } from "../../../../../../shared/employeePayroll";
import type { PayrollAttendanceCounts } from "../../../../../../shared/employeeAttendance";
import { downloadBlob } from "../../../utils/downloadBlob";
import { createTableExport } from "../../../utils/tableExport";
import { payrollExportTable } from "../payrollExportTable";
import { payrollRunReference } from "../payrollPresentation";
import { usePayrollComponentLabel } from "./useEmployeePayroll";

export function usePayrollExport(options: {
  payroll: () => PayrollRunDetail | undefined;
  attendance: () => PayrollAttendanceCounts | undefined;
  blocked: () => boolean;
}) {
  const { t } = useI18n();
  const componentLabel = usePayrollComponentLabel();
  const exporting = ref(false);
  const exportError = ref("");
  async function exportExcel() {
    const payroll = options.payroll();
    if (!payroll?.payslips.length || options.blocked() || exporting.value)
      return;
    exporting.value = true;
    exportError.value = "";
    try {
      const { headers, rows } = payrollExportTable(
        payroll,
        options.attendance(),
        t,
        componentLabel,
      );
      const blob = await createTableExport(
        "xlsx",
        headers,
        rows,
        [],
        "Payroll",
      );
      downloadBlob(
        blob,
        `payroll-${payroll.run.periodStart}-${payrollRunReference(payroll.run.id)}.xlsx`,
      );
    } catch {
      exportError.value = t("payroll.exportFailed");
    } finally {
      exporting.value = false;
    }
  }
  return { exporting, exportError, exportExcel };
}
