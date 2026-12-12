import { computed } from "vue";
import { useRoute } from "vue-router";
import {
  Armchair,
  BadgeDollarSign,
  BarChart3,
  CalendarClock,
  ContactRound,
  ClipboardList,
  CreditCard,
  Images,
  LayoutDashboard,
  ListTree,
  Package,
  Palette,
  Printer,
  QrCode,
  Receipt,
  Send,
  ShoppingCart,
  SlidersHorizontal,
  Store,
  Tags,
  Truck,
  Users,
  Utensils,
  type LucideIcon,
} from "lucide-vue-next";
import {
  controlPageIds,
  controlPages,
  type ControlPage,
} from "../../../../shared/controlPages";
import {
  controlModules,
  controlModuleSections,
  type ControlModule,
} from "../../../../shared/controlNavigation";
import { useAdminStore } from "../stores/admin";
import { mobileOverviewPath } from "../utils/mobileWorkspace";

const moduleIcons = {
  menu: Utensils,
  products: Package,
  service: ClipboardList,
  selling: ShoppingCart,
  employees: ContactRound,
  business: Store,
} satisfies Record<ControlModule, LucideIcon>;
const groups = controlModules.map((module) => ({
  ...module,
  icon: moduleIcons[module.id],
}));

const pageNavigation = {
  overview: { group: "menu", icon: LayoutDashboard },
  users: { group: "business", icon: Users },
  employeeOverview: { group: "employees", icon: LayoutDashboard },
  employees: { group: "employees", icon: Users },
  employeeAttendance: { group: "employees", icon: CalendarClock },
  employeeShiftAssignments: { group: "employees", icon: ListTree },
  employeePayroll: { group: "employees", icon: BadgeDollarSign },
  payrollSummaryReport: { group: "employees", icon: BarChart3 },
  employeeCommissionSummaryReport: { group: "employees", icon: BarChart3 },
  employeeSalaryAdvances: { group: "employees", icon: CreditCard },
  employeeSalaryComponents: { group: "employees", icon: ListTree },
  employeeLeaveRequests: { group: "employees", icon: ClipboardList },
  employeePositions: { group: "employees", icon: ContactRound },
  employeeDepartments: { group: "employees", icon: ListTree },
  employeeEmploymentTypes: { group: "employees", icon: ClipboardList },
  employeeSeparationReasons: { group: "employees", icon: Tags },
  employeeShiftSettings: { group: "employees", icon: CalendarClock },
  employeeSpaCommissionRates: { group: "employees", icon: BadgeDollarSign },
  employeeLeaveTypes: { group: "employees", icon: Tags },
  business: { group: "business", icon: Store },
  tags: { group: "business", icon: Tags },
  branches: { group: "business", icon: Store },
  appearance: { group: "menu", icon: Palette },
  catalog: { group: "menu", icon: Package },
  products: { group: "products", icon: Package },
  productOverview: { group: "products", icon: LayoutDashboard },
  productCategories: { group: "products", icon: ListTree },
  menus: { group: "products", icon: ListTree },
  priceLists: { group: "products", icon: Tags },
  managePrices: { group: "products", icon: BadgeDollarSign },
  sellingOverview: { group: "selling", icon: LayoutDashboard },
  cashierShiftOverview: { group: "selling", icon: CreditCard },
  posProfiles: { group: "selling", icon: SlidersHorizontal },
  documentSeries: { group: "selling", icon: Receipt },
  revenueGroups: { group: "products", icon: Tags },
  deliveryCompanies: { group: "selling", icon: Truck },
  posSaleTypes: { group: "selling", icon: Tags },
  posPaymentTypes: { group: "selling", icon: CreditCard },
  currencyExchange: { group: "selling", icon: BadgeDollarSign },
  printers: { group: "selling", icon: Printer },
  posCustomers: { group: "selling", icon: Users },
  salesList: { group: "selling", icon: Receipt },
  pendingSales: { group: "selling", icon: CalendarClock },
  tablePlan: { group: "selling", icon: Armchair },
  workingDays: { group: "selling", icon: CalendarClock },
  cashierShifts: { group: "selling", icon: CreditCard },
  saleSummaryReport: { group: "selling", icon: BarChart3 },
  saleTransactionReport: { group: "selling", icon: BarChart3 },
  hourlySaleSummary: { group: "selling", icon: BarChart3 },
  topSaleReport: { group: "selling", icon: BarChart3 },
  paymentTypeBreakdown: { group: "selling", icon: BarChart3 },
  voidSaleReport: { group: "selling", icon: BarChart3 },
  saleAnalyticsReport: { group: "selling", icon: BarChart3 },
  orders: { group: "service", icon: ClipboardList },
  bookings: { group: "service", icon: CalendarClock },
  tables: { group: "selling", icon: Armchair },
  telegramNotifications: { group: "business", icon: Send },
  reports: { group: "menu", icon: BarChart3 },
  banners: { group: "menu", icon: Images },
  qrDesigns: { group: "menu", icon: QrCode },
} satisfies Record<ControlPage, { group: ControlModule; icon: LucideIcon }>;

export function workspacePageRoute(
  page: ControlPage,
  group: ControlModule,
  mobile = false,
) {
  if (page === "overview" && mobile) return mobileOverviewPath;
  return group !== pageNavigation[page].group
    ? { path: controlPages[page].path, query: { navModule: group } }
    : controlPages[page].path;
}

export function useWorkspaceNavigation() {
  const store = useAdminStore();
  const route = useRoute();
  const visibleGroups = computed(() =>
    groups
      .map((group) => ({
        ...group,
        sections: controlModuleSections(group.id, (page) =>
          store.canAccessPage(page),
        ),
      }))
      .filter((group) => group.sections.length > 0),
  );
  const activeGroupId = computed(() => {
    const page = controlPageIds.find((id) => id === route.name);
    if (!page) return null;
    const shortcutGroup = visibleGroups.value.find((group) =>
      group.id === route.query.navModule && group.sections.some(section => section.includes(page)),
    );
    const groupId = shortcutGroup?.id ?? pageNavigation[page].group;
    return visibleGroups.value.some((group) => group.id === groupId)
      ? groupId
      : null;
  });
  return { visibleGroups, activeGroupId, pageNavigation };
}
