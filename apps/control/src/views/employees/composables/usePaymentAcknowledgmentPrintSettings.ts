import { computed, ref, type Ref } from "vue";
import type { PayrollPrintData } from "../../../../../../shared/employeePayroll";
import { useAdminStore } from "../../../stores/admin";

export const paymentAcknowledgmentLayouts = ["form", "table"] as const;
export type PaymentAcknowledgmentPrintSettings = {
  layout: (typeof paymentAcknowledgmentLayouts)[number];
  compact: boolean;
  showBranch: boolean;
  payslipIds: string[];
};

function readSettings(
  key: string,
  runId: string,
): PaymentAcknowledgmentPrintSettings {
  const defaults: PaymentAcknowledgmentPrintSettings = {
    layout: "form",
    compact: false,
    showBranch: true,
    payslipIds: [],
  };
  try {
    const saved = JSON.parse(localStorage.getItem(key) ?? "null") as Partial<
      PaymentAcknowledgmentPrintSettings & { runId: string }
    > | null;
    if (!saved) return defaults;
    return {
      layout: saved.layout === "table" ? "table" : defaults.layout,
      compact: saved.compact === true,
      showBranch: saved.showBranch !== false,
      payslipIds:
        saved.runId === runId && Array.isArray(saved.payslipIds)
          ? saved.payslipIds.filter((id) => typeof id === "string" && id)
          : defaults.payslipIds,
    };
  } catch {
    return defaults;
  }
}

export function usePaymentAcknowledgmentPrintSettings(
  runId: string,
  data: Ref<PayrollPrintData | undefined>,
) {
  const store = useAdminStore();
  const key = `payroll-acknowledgment-print-v1:${store.business.id}:${store.user.id}`;
  const settings = ref(readSettings(key, runId));
  const employeeOptions = computed(() =>
    (data.value?.payslips ?? []).map(({ id, employeeName, employeeCode }) => ({
      value: id,
      label: `${employeeName} · ${employeeCode}`,
    })),
  );

  function saveSettings(next: PaymentAcknowledgmentPrintSettings) {
    settings.value = next;
    try {
      localStorage.setItem(key, JSON.stringify({ ...next, runId }));
    } catch {
      // The selected settings are still available for this print session.
    }
  }

  return { settings, employeeOptions, saveSettings };
}
