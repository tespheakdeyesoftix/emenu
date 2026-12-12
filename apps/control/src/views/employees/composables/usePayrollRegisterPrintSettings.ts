import { computed, ref, type Ref } from "vue";
import type { PayrollPrintData } from "../../../../../../shared/employeePayroll";
import { useAdminStore } from "../../../stores/admin";
import {
  payrollPrintComponents,
  type payrollRegisterSignatureKeys,
} from "../payrollPresentation";
import { usePayrollComponentLabel } from "./useEmployeePayroll";

export type PayrollRegisterPrintSettings = {
  showBranch: boolean;
  showSignatures: boolean;
  signatures: Record<(typeof payrollRegisterSignatureKeys)[number], boolean>;
  hiddenCodes: string[];
};

function readSettings(key: string): PayrollRegisterPrintSettings {
  const defaults: PayrollRegisterPrintSettings = {
    showBranch: true,
    showSignatures: true,
    signatures: { preparedBy: true, reviewedBy: true, approvedBy: true },
    hiddenCodes: [],
  };
  try {
    const saved = JSON.parse(
      localStorage.getItem(key) ?? "null",
    ) as Partial<PayrollRegisterPrintSettings> | null;
    return {
      showBranch: saved?.showBranch !== false,
      showSignatures: saved?.showSignatures !== false,
      signatures: {
        preparedBy: saved?.signatures?.preparedBy !== false,
        reviewedBy: saved?.signatures?.reviewedBy !== false,
        approvedBy: saved?.signatures?.approvedBy !== false,
      },
      hiddenCodes: Array.isArray(saved?.hiddenCodes)
        ? saved.hiddenCodes.filter((code) => typeof code === "string")
        : defaults.hiddenCodes,
    };
  } catch {
    return defaults;
  }
}

export function usePayrollRegisterPrintSettings(
  data: Ref<PayrollPrintData | undefined>,
) {
  const store = useAdminStore();
  const componentLabel = usePayrollComponentLabel();
  const key = `payroll-register-print-v1:${store.business.id}:${store.user.id}`;
  const settings = ref(readSettings(key));
  const components = computed(() =>
    data.value
      ? payrollPrintComponents(data.value).map((component) => ({
          code: component.code,
          label: componentLabel(component),
        }))
      : [],
  );

  function saveSettings(next: PayrollRegisterPrintSettings) {
    settings.value = next;
    try {
      localStorage.setItem(key, JSON.stringify(next));
    } catch {
      // The settings are still available for this print session.
    }
  }

  return { settings, components, saveSettings };
}
