import { ref, watch } from "vue";
import type { ControlPage } from "../../../../shared/controlPages";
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

function storedOpen(section: "reports" | "settings") {
  const storageKey = `angkor_emenu_control_selling_${section}_open`;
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
  function sectionKind(module: ControlModule, section: ControlPage[]) {
    if (module !== "selling") return null;
    if (section.some((page) => reportPages.has(page))) return "reports";
    if (section.some((page) => settingsPages.has(page))) return "settings";
    return null;
  }
  function sectionOpen(module: ControlModule, section: ControlPage[]) {
    const kind = sectionKind(module, section);
    return kind === "reports"
      ? reportsOpen.value
      : kind === "settings"
        ? settingsOpen.value
        : true;
  }
  function toggleSection(module: ControlModule, section: ControlPage[]) {
    const kind = sectionKind(module, section);
    if (kind === "reports") reportsOpen.value = !reportsOpen.value;
    if (kind === "settings") settingsOpen.value = !settingsOpen.value;
  }
  return {
    reportsOpen,
    settingsOpen,
    sectionKind,
    sectionOpen,
    toggleSection,
  };
}
