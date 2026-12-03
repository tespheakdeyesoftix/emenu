import tablePlanEn from "./locales/tablePlan.en.json";
import tablePlanKm from "./locales/tablePlan.km.json";
import reportsEn from "./locales/saleReports.en.json";
import reportsKm from "./locales/saleReports.km.json";
import {
  saleReportDefinitions,
  saleReportKinds,
} from "../../../shared/saleReports";
import { createI18n } from "vue-i18n";
import en from "./locales/en.json";
import km from "./locales/km.json";
import dashboardEn from "./locales/salesDashboard.en.json";
import dashboardKm from "./locales/salesDashboard.km.json";
import summaryEn from "./locales/saleSummary.en.json";
import summaryKm from "./locales/saleSummary.km.json";
import operationsEn from "./locales/operations.en.json";
import operationsKm from "./locales/operations.km.json";
import saleFormEn from "./locales/saleForm.en.json";
import saleFormKm from "./locales/saleForm.km.json";
import branchesEn from "./locales/branches.en.json";
import branchesKm from "./locales/branches.km.json";

export type ControlLocale = "en" | "km";

export const CONTROL_LOCALE_KEY = "angkor_emenu_control_language";

const savedLocale = localStorage.getItem(CONTROL_LOCALE_KEY);
const initialLocale: ControlLocale = savedLocale === "en" ? "en" : "km";

document.documentElement.lang = initialLocale;

export const i18n = createI18n({
  legacy: false,
  locale: initialLocale,
  fallbackLocale: "km",
  messages: {
    en: {
      ...en,
      tablePlan: tablePlanEn,
      operations: operationsEn,
      saleForm: saleFormEn,
      branches: branchesEn,
      nav: {
        ...en.nav,
        branches: branchesEn.title,
        workingDays: operationsEn.workingDays,
        cashierShifts: operationsEn.cashierShifts,
        saleSummaryReport: summaryEn.title,
        ...Object.fromEntries(
          saleReportKinds
            .filter((kind) => kind !== "sale-summary")
            .map((kind) => [
              saleReportDefinitions[kind].page,
              reportsEn[kind].title,
            ]),
        ),
      },
      salesDashboard: dashboardEn,
      saleReports: reportsEn,
      saleSummary: summaryEn,
    },
    km: {
      ...km,
      tablePlan: tablePlanKm,
      operations: operationsKm,
      saleForm: saleFormKm,
      branches: branchesKm,
      nav: {
        ...km.nav,
        branches: branchesKm.title,
        workingDays: operationsKm.workingDays,
        cashierShifts: operationsKm.cashierShifts,
        saleSummaryReport: summaryKm.title,
        ...Object.fromEntries(
          saleReportKinds
            .filter((kind) => kind !== "sale-summary")
            .map((kind) => [
              saleReportDefinitions[kind].page,
              reportsKm[kind].title,
            ]),
        ),
      },
      salesDashboard: dashboardKm,
      saleReports: reportsKm,
      saleSummary: summaryKm,
    },
  },
});
