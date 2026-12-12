import type { ControlPage } from "./controlPages";

export const controlModules = [
  {
    id: "menu",
    label: "Menu",
    sections: [
      ["overview", "catalog"],
      ["appearance", "banners", "qrDesigns"],
      ["reports"],
    ],
    shortcuts: [{ page: "menus", after: "catalog" }, { page: "managePrices", after: "menus" }],
    additionalPages: [],
  },
  {
    id: "products",
    label: "Product Management",
    sections: [["productOverview", "products", "productCategories", "menus", "revenueGroups", "priceLists", "managePrices"]],
    additionalPages: [],
  },
  {
    id: "service",
    label: "Services",
    sections: [["orders"], ["bookings"]],
    additionalPages: [],
  },
  {
    id: "selling",
    label: "Selling",
    sections: [
      ["sellingOverview", "cashierShiftOverview", "salesList", "pendingSales", "tablePlan", "workingDays", "cashierShifts", "posCustomers"],
      ["saleSummaryReport", "saleTransactionReport", "hourlySaleSummary", "topSaleReport", "paymentTypeBreakdown", "voidSaleReport", "saleAnalyticsReport"],
      [
        "posProfiles",
        "tables",
        "documentSeries",
        "posSaleTypes",
        "posPaymentTypes",
        "currencyExchange",
        "deliveryCompanies",
        "printers",
      ],
    ],
    shortcuts: [{ page: "priceLists", after: "posSaleTypes" }],
    additionalPages: [],
  },
  {
    id: "employees",
    label: "Employee Management",
    sections: [
      ["employeeOverview", "employees"],
      ["employeeAttendance", "employeeShiftAssignments", "employeeLeaveRequests"],
      ["employeePayroll", "employeeSalaryAdvances"],
      ["payrollSummaryReport", "employeeCommissionSummaryReport"],
      ["employeePositions", "employeeDepartments", "employeeEmploymentTypes", "employeeSeparationReasons", "employeeShiftSettings", "employeeSpaCommissionRates", "employeeLeaveTypes", "employeeSalaryComponents"],
    ],
    additionalPages: [],
  },
  {
    id: "business",
    label: "Business",
    sections: [["business", "branches", "users", "tags", "telegramNotifications"]],
    additionalPages: [],
  },
] as const satisfies readonly {
  id: string;
  label: string;
  sections: readonly (readonly ControlPage[])[];
  additionalPages: readonly ControlPage[];
  shortcuts?: readonly { page: ControlPage; after: ControlPage }[];
}[];

export type ControlModule = (typeof controlModules)[number]["id"];
export const controlModuleIds = controlModules.map((module) => module.id);
export function controlModulePages(id: ControlModule): ControlPage[] {
  const module = controlModules.find((module) => module.id === id)!;
  return [...module.sections.flat(), ...module.additionalPages];
}
export function hiddenModulePages(modules: readonly unknown[]): ControlPage[] {
  return controlModuleIds
    .filter((id) => modules.includes(id))
    .flatMap(controlModulePages);
}

// Shortcuts reuse their owning page's permissions and do not make a hidden module visible.
export function controlModuleSections(id: ControlModule, canAccess: (page: ControlPage) => boolean = () => true): ControlPage[][] {
  const module = controlModules.find(module => module.id === id)!;
  if (!module.sections.some(section => section.some(canAccess))) return [];
  const sections: ControlPage[][] = module.sections.map(section => [...section]);
  if ("shortcuts" in module) for (const shortcut of module.shortcuts) {
    const section = sections.find(section => section.includes(shortcut.after));
    if (section && !section.includes(shortcut.page)) section.splice(section.indexOf(shortcut.after) + 1, 0, shortcut.page);
  }
  return sections.map(section => section.filter(canAccess)).filter(section => section.length > 0);
}
