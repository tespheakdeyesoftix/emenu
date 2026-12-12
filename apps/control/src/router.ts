import { controlTokenStorage } from "./utils/controlToken";
import { createRouter, createWebHistory, loadRouteLocation } from "vue-router";
import AppShell from "./components/AppShell.vue";
import OverviewView from "./views/OverviewView.vue";
import LoginView from "./views/LoginView.vue";
import WorkspaceUnavailableView from "./views/WorkspaceUnavailableView.vue";
import { controlPageIds, controlPages, type ControlPage } from "../../../shared/controlPages";
import { useAdminStore } from "./stores/admin";
import { telegramOrderQuery } from "./utils/telegramOrderLink";
import { payrollRunDestination } from "./utils/payrollRunDestination";
import { isMobileWorkspace, isMobileWorkspaceRoute, mobileOverviewPath, mobileWorkspaceRoutes } from "./utils/mobileWorkspace";

const pages = {
  overview: OverviewView,
  business: () => import("./views/BusinessView.vue"),
  branches: () => import("./views/branches/BranchesView.vue"),
  tags: () => import("./views/TagsView.vue"),
  users: () => import("./views/UsersView.vue"),
  employeeOverview: () => import("./views/employees/EmployeeOverviewView.vue"),
  employees: () => import("./views/employees/EmployeeListView.vue"),
  employeePayroll: () => import("./views/employees/EmployeePayrollView.vue"),
  payrollSummaryReport: () => import("./views/employees/reports/PayrollSummaryReport.vue"),
  employeeCommissionSummaryReport: () => import("./views/employees/reports/EmployeeCommissionSummaryReport.vue"),
  employeeSalaryAdvances: () => import("./views/employees/EmployeeSalaryAdvancesView.vue"),
  employeeSalaryComponents: () => import("./views/employees/EmployeeSalaryComponentsView.vue"),
  employeeAttendance: () => import("./views/employees/AttendanceView.vue"),
  employeeShiftAssignments: () => import("./views/employees/EmployeeShiftAssignmentsView.vue"),
  employeeLeaveRequests: () => import("./views/employees/LeaveRequestsView.vue"),
  employeePositions: () => import("./views/employees/EmployeeSettingsView.vue"),
  employeeDepartments: () => import("./views/employees/EmployeeSettingsView.vue"),
  employeeEmploymentTypes: () => import("./views/employees/EmployeeSettingsView.vue"),
  employeeSeparationReasons: () => import("./views/employees/EmployeeSettingsView.vue"),
  employeeShiftSettings: () => import("./views/employees/AttendanceShiftSettingsView.vue"),
  employeeSpaCommissionRates: () => import("./views/employees/SpaCommissionRatesView.vue"),
  employeeLeaveTypes: () => import("./views/employees/EmployeeSettingsView.vue"),
  appearance: () => import("./views/AppearanceView.vue"),
  catalog: () => import("./views/product_managements/CatalogView.vue"),
  products: () => import("./views/product_managements/Products.vue"),
  productOverview: () => import("./views/product_managements/overview.vue"),
  productCategories: () => import("./views/product_managements/Categories.vue"),
  menus: () => import("./views/product_managements/MenusView.vue"),
  priceLists: () => import("./views/product_managements/PriceListsView.vue"),
  managePrices: () => import("./views/product_managements/ManagePricesView.vue"),
  sellingOverview: () => import("./views/sale_dashboard/SellingOverviewView.vue"),
  cashierShiftOverview: () => import("./views/sale_dashboard/CashierShiftOverview.vue"),
  posProfiles: () => import("./views/PosProfilesView.vue"),
  documentSeries: () => import("./views/DocumentSeriesView.vue"),
  revenueGroups: () => import("./views/product_managements/RevenueGroupsView.vue"),
  deliveryCompanies: () => import("./views/DeliveryCompaniesView.vue"),
  posSaleTypes: () => import("./views/PosSaleTypesView.vue"),
  posPaymentTypes: () => import("./views/PosPaymentTypesView.vue"),
  currencyExchange: () => import('./views/currency_exchange/CurrencyExchangeView.vue'),
  printers: () => import("./views/PrintersView.vue"),
  posCustomers: () => import("./views/PosCustomersView.vue"),
  salesList: () => import("./views/sales/SalesListView.vue"),
  pendingSales: () => import("./views/sales/pending_sale.vue"),
  tablePlan: () => import("./views/sales/TablePlan.vue"),
  workingDays: () => import("./views/working_days/working_days.vue"),
  cashierShifts: () => import("./views/cashier_shifts/cashier_shift.vue"),
  saleSummaryReport: () => import("./views/reports/sale_reports/sale_summary_report.vue"),
  saleTransactionReport: () => import("./views/reports/sale_reports/sale_transaction_report.vue"),
  hourlySaleSummary: () => import("./views/reports/sale_reports/hourly_sale_summary.vue"),
  topSaleReport: () => import("./views/reports/sale_reports/top_sale_product.vue"),
  paymentTypeBreakdown: () => import("./views/reports/sale_reports/payment_type_breakdown.vue"),
  voidSaleReport: () => import("./views/reports/sale_reports/void_sale_report.vue"),
  saleAnalyticsReport: () => import("./views/reports/sale_reports/sale_analytics_report.vue"),
  orders: () => import("./views/OrdersView.vue"),
  bookings: () => import("./views/bookings/BookingWorkspace.vue"),
  telegramNotifications: () => import("./views/TelegramNotificationsView.vue"),
  reports: () => import("./views/ReportsView.vue"),
  tables: () => import("./views/TablesView.vue"),
  banners: () => import("./views/BannersView.vue"),
  qrDesigns: () => import("./views/QrDesignsView.vue"),
} satisfies Record<ControlPage, unknown>;

const router = createRouter({
  history: createWebHistory(),
  routes: [
    { path: "/login", component: LoginView },
    { path: "/booking-summary/:token", component: () => import("./views/bookings/PublicBookingSummaryView.vue"), meta: { publicBooking: true } },
    { path: "/invoice/:token", component: () => import("./views/sales/PublicInvoiceView.vue"), meta: { publicInvoice: true } },
    {
      path: "/",
      component: AppShell,
      children: [
        { path: "branch-settings", redirect: "/selling/document-series" },
        { path: "home", name: mobileWorkspaceRoutes.home, component: () => import("./views/mobile/MobileHomeView.vue") },
        { path: "manage/:module?", name: mobileWorkspaceRoutes.manage, component: () => import("./views/mobile/MobileManageView.vue") },
        { path: "search", name: mobileWorkspaceRoutes.search, component: () => import("./views/mobile/MobileSearchView.vue") },
        { path: "notifications", name: mobileWorkspaceRoutes.notifications, component: () => import("./views/mobile/MobileNotificationsView.vue") },
        { path: "account", name: mobileWorkspaceRoutes.account, component: () => import("./views/mobile/MobileAccountView.vue") },
        ...controlPageIds.map((name) => ({
          path: name === "bookings" ? "bookings/:bookingId?"
            : name === "employeePayroll" ? `${controlPages[name].path.slice(1)}/:payrollId?`
            : controlPages[name].path.slice(1),
          ...(name === "overview" ? { alias: mobileOverviewPath } : {}),
          name,
          component: pages[name],
        })),
        { path: "workspace-unavailable", name: "workspace-unavailable", component: WorkspaceUnavailableView },
      ],
    },
  ],
});

router.beforeEach(async (to, from) => {
  if (to.meta.publicInvoice || to.meta.publicBooking) return;
  const hasToken = Boolean(controlTokenStorage().getItem("mf_token"));
  const orderAlert = to.name === "orders" || to.path === "/login" ? telegramOrderQuery(to.query) : undefined;
  const payroll = to.name === "employeePayroll" ? payrollRunDestination(to.params.payrollId) : undefined;
  const loginQuery = to.name === "posProfiles" ? { next: "posProfiles" } : payroll?.params ?? orderAlert;
  if (to.path !== "/login" && !hasToken) return { path: "/login", query: loginQuery };
  if (to.path === "/login" && hasToken && to.query.next === "posProfiles") return { name: "posProfiles" };
  if (to.path === "/login" && hasToken) return payrollRunDestination(to.query.payrollId) ??
    (orderAlert ? { name: "orders", query: orderAlert } : "/");
  if (to.path === "/" && isMobileWorkspace())
    return { name: mobileWorkspaceRoutes.home, replace: true };
  if (isMobileWorkspaceRoute(to.name) && !isMobileWorkspace()) return { path: "/", replace: true };

  const page = controlPageIds.find((id) => id === to.name);
  if (!page) return;
  const store = useAdminStore();
  if (page !== from.name && (!store.loaded || store.canAccessPage(page))) {
    // Download the view while access is checked. Vue Router handles import
    // errors if navigation proceeds and the download fails.
    void loadRouteLocation(to).catch(() => undefined);
  }
  try {
    const accessible = await store.ensureWorkspaceAccess();
    if (accessible.includes(page)) return;
    if (page === "overview" && to.path === "/" && accessible.length)
      return { name: accessible[0], replace: true };
  } catch {
    if (!controlTokenStorage().getItem("mf_token")) return { path: "/login", query: loginQuery };
    return { name: "workspace-unavailable", query: { reason: "connection", retry: to.fullPath }, replace: true };
  }
  return { name: "workspace-unavailable", replace: true };
});

export default router;
