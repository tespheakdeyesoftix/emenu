import { computed, onScopeDispose, ref, shallowRef, watch } from "vue";
import { useI18n } from "vue-i18n";
import {
  payrollEndpoint,
  type PayrollPrintData,
  type PayrollPrintType,
  type PayrollRun,
} from "../../../../../../shared/employeePayroll";
import { useAdminStore } from "../../../stores/admin";
import {
  printFontFaces,
  printReportDocument,
} from "../../reports/sale_reports/services/printSaleSummaryDocument";
import { payrollPrintDocument } from "../payrollPrintDocument";
import { employeeError } from "./employeeClient";
import { usePayrollComponentLabel } from "./useEmployeePayroll";

export function usePayrollPrint(props: { run: PayrollRun }) {
  const { t, locale } = useI18n();
  const store = useAdminStore();
  const componentLabel = usePayrollComponentLabel();
  const type = ref<PayrollPrintType>("register");
  const employee = ref("");
  const data = shallowRef<PayrollPrintData>();
  const error = ref("");
  const loading = ref(false);
  const printing = ref(false);
  let request: AbortController | undefined;
  let printer: AbortController | undefined;
  onScopeDispose(() => {
    request?.abort();
    printer?.abort();
  });

  const options = computed(() => [
    { value: "register", label: t("payroll.approvalRegister") },
    ...(props.run.allowedActions?.includes("record-payment")
      ? [{ value: "acknowledgment", label: t("payroll.paymentAcknowledgment") }]
      : []),
  ]);
  const employeeOptions = computed(() => [
    { value: "", label: t("payroll.allEmployees") },
    ...(data.value?.payslips ?? []).map(
      ({ id, employeeName, employeeCode }) => ({
        value: id,
        label: `${employeeName} · ${employeeCode}`,
      }),
    ),
  ]);
  const title = computed(
    () =>
      options.value.find(({ value }) => value === type.value)?.label ??
      t("payroll.print"),
  );
  const documentHtml = (report: PayrollPrintData) =>
    payrollPrintDocument(
      report,
      type.value,
      employee.value,
      locale.value,
      (key, values) => (values ? t(key, values) : t(key)),
      componentLabel,
    );
  const preview = computed(() =>
    data.value &&
    !(type.value === "acknowledgment" && !data.value.payslips.length)
      ? documentHtml(data.value).replace("/*FONT_FACES*/", () =>
          printFontFaces(),
        )
      : "",
  );
  const reportError = (cause: unknown) =>
    employeeError(cause, t("payroll.requestFailed"), locale.value);

  function getData(signal: AbortSignal) {
    return store.request(
      `${payrollEndpoint}/${encodeURIComponent(props.run.id)}/print-data?type=${type.value}&revision=${props.run.revision}`,
      { signal },
    ) as Promise<PayrollPrintData>;
  }

  async function load() {
    request?.abort();
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    employee.value = "";
    data.value = undefined;
    try {
      const result = await getData(controller.signal);
      if (!controller.signal.aborted) data.value = result;
    } catch (cause) {
      if (!controller.signal.aborted) error.value = reportError(cause);
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }

  async function print() {
    if (!preview.value || printing.value) return;
    const controller = new AbortController();
    printer = controller;
    printing.value = true;
    error.value = "";
    try {
      const report = await getData(controller.signal);
      if (controller.signal.aborted) return;
      data.value = report;
      await printReportDocument(
        documentHtml(report),
        title.value,
        controller.signal,
        { width: type.value === "register" ? 1040 : 704 },
      );
    } catch (cause) {
      if (!controller.signal.aborted) error.value = reportError(cause);
    } finally {
      printing.value = false;
    }
  }

  watch([type, () => props.run.revision], load, { immediate: true });
  return {
    type,
    employee,
    options,
    employeeOptions,
    title,
    preview,
    loading,
    printing,
    error,
    load,
    print,
  };
}
