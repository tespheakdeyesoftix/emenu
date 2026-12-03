import type { ControlPage } from "./controlPages";

export const controlModules = [
  {
    id: "menu",
    label: "Menu",
    sections: [
      ["overview", "catalog", "menus", "revenueGroups"],
      ["appearance", "banners", "qrDesigns"],
      ["reports"],
    ],
    additionalPages: ["priceLists", "managePrices"],
  },
  {
    id: "service",
    label: "Services",
    sections: [["orders", "bookings"]],
    additionalPages: [],
  },
  {
    id: "selling",
    label: "Selling",
    sections: [
      ["sellingOverview", "salesList", "pendingSales", "tablePlan", "workingDays", "cashierShifts", "posCustomers"],
      ["saleSummaryReport", "saleTransactionReport", "hourlySaleSummary", "topSaleReport", "paymentTypeBreakdown", "voidSaleReport"],
      [
        "posProfiles",
        "tables",
        "documentSeries",
        "posSaleTypes",
        "posPaymentTypes",
        "deliveryCompanies",
        "printers",
      ],
    ],
    additionalPages: [],
  },
  {
    id: "business",
    label: "Business",
    sections: [["business", "branches", "users", "telegramNotifications"]],
    additionalPages: [],
  },
] as const satisfies readonly {
  id: string;
  label: string;
  sections: readonly (readonly ControlPage[])[];
  additionalPages: readonly ControlPage[];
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
