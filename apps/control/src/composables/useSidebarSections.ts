import { ref, watch } from "vue";
import { employeeAttendanceControlPages, employeeSettingsControlPages, type ControlPage } from "../../../../shared/controlPages";
import {
  controlModules,
  type ControlModule,
} from "../../../../shared/controlNavigation";

const reportPages = new Set<ControlPage>([
  "saleSummaryReport",
  "saleTransactionReport",
  "hourlySaleSummary",
  "topSaleReport",
  "paymentTypeBreakdown",
  "voidSaleReport",
  "saleAnalyticsReport",
]);
const selling = controlModules.find((module) => module.id === "selling")!;
const settingsPages = new Set<ControlPage>([
  ...selling.sections[2],
  ...selling.shortcuts.map((shortcut) => shortcut.page),
]);

export function sectionKind(module: ControlModule, section: ControlPage[]) {
  if (module === "employees") {
    if (employeeAttendanceControlPages.some(page => section.includes(page))) return "attendance";
    return section.some(page => employeeSettingsControlPages.includes(page)) ? "settings" : null;
  }
  if (module !== "selling") return null;
  if (section.some((page) => reportPages.has(page))) return "reports";
  if (section.some((page) => settingsPages.has(page))) return "settings";
  return null;
}

function storedOpen(section: "reports" | "settings" | "attendance", module: "selling" | "employees" = "selling") {
  const storageKey = `angkor_emenu_control_${module}_${section}_open`;
  const open = ref(true);
  try {
    open.value = localStorage.getItem(storageKey) !== "false";
  } catch {
    /* Session preference still works. */
  }
  watch(
    open,
    (value) => {
      try {
        localStorage.setItem(storageKey, String(value));
      } catch {
        /* Storage may be unavailable. */
      }
    },
    { flush: "sync" },
  );
  return open;
}

export function useSidebarSections() {
  const reportsOpen = storedOpen("reports");
  const settingsOpen = storedOpen("settings");
  const employeeSettingsOpen = storedOpen("settings", "employees");
  const attendanceOpen = storedOpen("attendance", "employees");
  function sectionOpen(module: ControlModule, section: ControlPage[]) {
    const kind = sectionKind(module, section);
    if (kind === "attendance") return attendanceOpen.value;
    return kind === "reports"
      ? reportsOpen.value
      : kind === "settings"
        ? (module === "employees" ? employeeSettingsOpen : settingsOpen).value
        : true;
  }
  function toggleSection(module: ControlModule, section: ControlPage[]) {
    const kind = sectionKind(module, section);
    if (kind === "attendance") attendanceOpen.value = !attendanceOpen.value;
    if (kind === "reports") reportsOpen.value = !reportsOpen.value;
    if (kind === "settings") {
      const open = module === "employees" ? employeeSettingsOpen : settingsOpen;
      open.value = !open.value;
    }
  }
  return {
    reportsOpen,
    settingsOpen,
    sectionKind,
    sectionOpen,
    toggleSection,
  };
}
