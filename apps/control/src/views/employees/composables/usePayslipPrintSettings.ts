import { computed, ref } from "vue";
import type { PayrollPrintData } from "../../../../../../shared/employeePayroll";
import { useAdminStore } from "../../../stores/admin";
import { payrollPrintComponents } from "../payrollPresentation";
import { usePayrollComponentLabel } from "./useEmployeePayroll";

export const payslipLayouts = ["detailed", "compact", "cards"] as const;
export type PayslipLayout = (typeof payslipLayouts)[number];
export const payslipsPerPageOptions = [
  1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12,
] as const;
export type PayslipsPerPage = (typeof payslipsPerPageOptions)[number];
export const payslipTotalsDisplays = ["kpi", "compact", "net"] as const;
export type PayslipPrintPreferences = {
  layout: PayslipLayout;
  perPage: PayslipsPerPage;
  cutLines: boolean;
  componentColumns: boolean;
  hideZeroAmounts: boolean;
  showBranch: boolean;
  totalsDisplay: (typeof payslipTotalsDisplays)[number];
  payslipIds: string[];
  hiddenCodes: string[];
};

function readPreferences(key: string, runId: string): PayslipPrintPreferences {
  const defaults: PayslipPrintPreferences = {
    layout: "detailed",
    perPage: 2,
    cutLines: true,
    componentColumns: false,
    hideZeroAmounts: false,
    showBranch: true,
    totalsDisplay: "kpi",
    payslipIds: [],
    hiddenCodes: [],
  };

  try {
    const saved = JSON.parse(localStorage.getItem(key) ?? "null") as Partial<
      PayslipPrintPreferences & { runId: string; employee: string }
    > | null;
    if (!saved) return defaults;
    const savedIds = Array.isArray(saved.payslipIds)
      ? saved.payslipIds.filter((id) => typeof id === "string" && id)
      : typeof saved.employee === "string" && saved.employee
        ? [saved.employee]
        : [];
    return {
      layout:
        payslipLayouts.find((layout) => layout === saved.layout) ??
        defaults.layout,
      perPage:
        payslipsPerPageOptions.find((count) => count === saved.perPage) ??
        defaults.perPage,
      cutLines:
        typeof saved.cutLines === "boolean"
          ? saved.cutLines
          : defaults.cutLines,
      componentColumns: saved.componentColumns === true,
      hideZeroAmounts: saved.hideZeroAmounts === true,
      showBranch: saved.showBranch !== false,
      totalsDisplay:
        payslipTotalsDisplays.find(
          (display) => display === saved.totalsDisplay,
        ) ?? defaults.totalsDisplay,
      payslipIds: saved.runId === runId ? savedIds : defaults.payslipIds,
      hiddenCodes: Array.isArray(saved.hiddenCodes)
        ? saved.hiddenCodes.filter((code) => typeof code === "string")
        : defaults.hiddenCodes,
    };
  } catch {
    return defaults;
  }
}

export function usePayslipPrintSettings(props: { data: PayrollPrintData }) {
  const store = useAdminStore();
  const componentLabel = usePayrollComponentLabel();
  const key = `payslip-print-v1:${store.business.id}:${store.user.id}`;
  const runId = props.data.run.id;
  const preferences = ref(readPreferences(key, runId));
  const employeeOptions = computed(() =>
    props.data.payslips.map(({ id, employeeName, employeeCode }) => ({
      value: id,
      label: `${employeeName} · ${employeeCode}`,
    })),
  );
  const components = computed(() => payrollPrintComponents(props.data));
  const settings = computed(() => {
    const current = preferences.value;
    const eligible = new Set(employeeOptions.value.map(({ value }) => value));
    return {
      ...current,
      payslipIds: current.payslipIds.filter((id) => eligible.has(id)),
    };
  });
  const visibleComponents = computed(() => {
    const hidden = new Set(settings.value.hiddenCodes);
    return components.value.filter(({ code }) => !hidden.has(code));
  });
  const payslips = computed(() => {
    const ids = new Set(settings.value.payslipIds);
    return ids.size
      ? props.data.payslips.filter(({ id }) => ids.has(id))
      : props.data.payslips;
  });

  function saveSettings(settings: PayslipPrintPreferences) {
    preferences.value = settings;
    try {
      localStorage.setItem(key, JSON.stringify({ ...settings, runId }));
    } catch {
      // Browser storage can be unavailable. Apply the settings for this preview.
    }
  }

  return {
    settings,
    saveSettings,
    employeeOptions,
    components,
    visibleComponents,
    payslips,
    componentLabel,
  };
}
