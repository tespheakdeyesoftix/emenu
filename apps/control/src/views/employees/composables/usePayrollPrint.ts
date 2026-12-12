import {
  computed,
  nextTick,
  onScopeDispose,
  ref,
  shallowRef,
  watch,
} from "vue";
import { useI18n } from "vue-i18n";
import {
  payrollEndpoint,
  type PayrollPrintData,
  type PayrollPrintType,
  type PayrollRun,
} from "../../../../../../shared/employeePayroll";
import type { ControlLocale } from "../../../i18n";
import { useAdminStore } from "../../../stores/admin";
import {
  printFontFaces,
  printReportDocument,
} from "../../reports/sale_reports/services/printSaleSummaryDocument";
import { payrollPrintDocument } from "../payrollPrintDocument";
import { employeeError } from "./employeeClient";
import { usePayrollComponentLabel } from "./useEmployeePayroll";
import { paginatePayslipDocument } from "../reports/components/payslipPrintDocument";
import { usePaymentAcknowledgmentPrintSettings } from "./usePaymentAcknowledgmentPrintSettings";
import { usePayrollRegisterPrintSettings } from "./usePayrollRegisterPrintSettings";

const reportTitles = {
  register: "payroll.approvalRegister",
  payslip: "payroll.payslipReport.title",
  acknowledgment: "payroll.paymentAcknowledgment",
};

export function usePayrollPrint(props: { run: PayrollRun }) {
  const { t, locale } = useI18n();
  const store = useAdminStore();
  const reportLocale = ref<ControlLocale>(locale.value === "km" ? "km" : "en");
  const translateReport = (
    key: string,
    values?: Record<string, string | number>,
  ) => t(key, values ?? {}, { locale: reportLocale.value });
  const componentLabel = usePayrollComponentLabel(translateReport);
  const type = ref<PayrollPrintType | "payslip">("register");
  const dataType = computed<PayrollPrintType>(() =>
    type.value === "payslip" ? "register" : type.value,
  );
  const data = shallowRef<PayrollPrintData>();
  const register = usePayrollRegisterPrintSettings(data);
  const acknowledgment = usePaymentAcknowledgmentPrintSettings(
    props.run.id,
    data,
  );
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
    { value: "register", label: t(reportTitles.register) },
    { value: "payslip", label: t(reportTitles.payslip) },
    ...(props.run.allowedActions?.includes("record-payment")
      ? [{ value: "acknowledgment", label: t(reportTitles.acknowledgment) }]
      : []),
  ]);
  const title = computed(() => translateReport(reportTitles[type.value]));
  const documentHtml = (report: PayrollPrintData) =>
    payrollPrintDocument(
      report,
      dataType.value === "register"
        ? { type: "register", settings: register.settings.value }
        : { type: "acknowledgment", settings: acknowledgment.settings.value },
      reportLocale.value,
      translateReport,
      componentLabel,
    );
  const preview = computed(() =>
    type.value !== "payslip" &&
    data.value &&
    !(type.value === "acknowledgment" && !data.value.payslips.length)
      ? documentHtml(data.value).replace("/*FONT_FACES*/", () =>
          printFontFaces(),
        )
      : "",
  );
  const canPrint = computed(() =>
    type.value === "payslip"
      ? Boolean(data.value?.payslips.length)
      : Boolean(preview.value),
  );
  const reportError = (cause: unknown) =>
    employeeError(cause, t("payroll.requestFailed"), locale.value);

  function getData(signal: AbortSignal) {
    return store.request(
      `${payrollEndpoint}/${encodeURIComponent(props.run.id)}/print-data?type=${dataType.value}&revision=${props.run.revision}`,
      { signal },
    ) as Promise<PayrollPrintData>;
  }

  async function load() {
    request?.abort();
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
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

  async function print(payslipDocument: () => string) {
    if (!canPrint.value || printing.value || loading.value) return;
    const controller = new AbortController();
    printer = controller;
    printing.value = true;
    error.value = "";
    try {
      const report = await getData(controller.signal);
      if (controller.signal.aborted) return;
      data.value = report;
      await nextTick();
      const html =
        type.value === "payslip" ? payslipDocument() : documentHtml(report);
      if (!html) throw new Error(t("payroll.requestFailed"));
      await printReportDocument(
        html,
        title.value,
        controller.signal,
        type.value === "payslip"
          ? { width: 816, paginate: paginatePayslipDocument }
          : {
              width:
                type.value === "register" ||
                acknowledgment.settings.value.layout === "table"
                  ? 1040
                  : 704,
            },
      );
    } catch (cause) {
      if (!controller.signal.aborted) error.value = reportError(cause);
    } finally {
      printing.value = false;
    }
  }

  watch([dataType, () => props.run.revision], load, { immediate: true });
  return {
    type,
    reportLocale,
    translateReport,
    data,
    register,
    acknowledgment,
    options,
    title,
    preview,
    canPrint,
    loading,
    printing,
    error,
    load,
    print,
  };
}
