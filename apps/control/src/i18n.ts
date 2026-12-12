import tablePlanEn from "./locales/tablePlan.en.json";
import tablePlanKm from "./locales/tablePlan.km.json";
import reportsEn from "./locales/saleReports.en.json";
import reportsKm from "./locales/saleReports.km.json";
import analyticsEn from "./locales/saleAnalytics.en.json";
import analyticsKm from "./locales/saleAnalytics.km.json";
import {
  saleReportDefinitions,
  saleReportKinds,
} from "../../../shared/saleReports";
import { createI18n } from "vue-i18n";
import en from "./locales/en.json";
import km from "./locales/km.json";
import dashboardEn from "./locales/salesDashboard.en.json";
import dashboardKm from "./locales/salesDashboard.km.json";
import overviewPrintEn from "./locales/overviewPrint.en.json";
import overviewPrintKm from "./locales/overviewPrint.km.json";
import shiftOverviewEn from './locales/shiftOverview.en.json';
import shiftOverviewKm from './locales/shiftOverview.km.json';
import summaryEn from "./locales/saleSummary.en.json";
import summaryKm from "./locales/saleSummary.km.json";
import operationsEn from "./locales/operations.en.json";
import operationsKm from "./locales/operations.km.json";
import saleFormEn from "./locales/saleForm.en.json";
import saleFormKm from "./locales/saleForm.km.json";
import branchesEn from "./locales/branches.en.json";
import branchesKm from "./locales/branches.km.json";
import attendanceEn from "./locales/attendance.en.json";
import attendanceKm from "./locales/attendance.km.json";
import spaCommissionEn from "./locales/spaCommission.en.json";
import spaCommissionKm from "./locales/spaCommission.km.json";
import payrollEn from "./locales/payroll.en.json";
import payrollKm from "./locales/payroll.km.json";
import payrollSummaryEn from "./locales/payrollSummary.en.json";
import payrollSummaryKm from "./locales/payrollSummary.km.json";
import employeeCommissionEn from "./locales/employeeCommission.en.json";
import employeeCommissionKm from "./locales/employeeCommission.km.json";
import advancesEn from "./locales/advances.en.json";
import advancesKm from "./locales/advances.km.json";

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
      attendance: attendanceEn,
      spaCommission: spaCommissionEn,
      payroll: payrollEn,
      payrollSummary: payrollSummaryEn,
      employeeCommission: employeeCommissionEn,
      advance: advancesEn,
      nav: {
        ...en.nav,
        cashierShiftOverview: shiftOverviewEn.title,
        branches: branchesEn.title,
        workingDays: operationsEn.workingDays,
        cashierShifts: operationsEn.cashierShifts,
        saleSummaryReport: summaryEn.title,
        payrollSummaryReport: payrollSummaryEn.title,
        employeeCommissionSummaryReport: employeeCommissionEn.title,
        saleAnalyticsReport: analyticsEn.title,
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
      overviewPrint: overviewPrintEn,
      shiftOverview: shiftOverviewEn,
      saleReports: reportsEn,
      saleSummary: summaryEn,
      saleAnalytics: analyticsEn,
    },
    km: {
      ...km,
      tablePlan: tablePlanKm,
      operations: operationsKm,
      saleForm: saleFormKm,
      branches: branchesKm,
      attendance: attendanceKm,
      spaCommission: spaCommissionKm,
      payroll: payrollKm,
      payrollSummary: payrollSummaryKm,
      employeeCommission: employeeCommissionKm,
      advance: advancesKm,
      nav: {
        ...km.nav,
        cashierShiftOverview: shiftOverviewKm.title,
        branches: branchesKm.title,
        workingDays: operationsKm.workingDays,
        cashierShifts: operationsKm.cashierShifts,
        saleSummaryReport: summaryKm.title,
        payrollSummaryReport: payrollSummaryKm.title,
        employeeCommissionSummaryReport: employeeCommissionKm.title,
        saleAnalyticsReport: analyticsKm.title,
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
      overviewPrint: overviewPrintKm,
      shiftOverview: shiftOverviewKm,
      saleReports: reportsKm,
      saleSummary: summaryKm,
      saleAnalytics: analyticsKm,
    },
  },
});
