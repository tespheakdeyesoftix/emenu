import {
  controlPageIds,
  controlPages,
  employeeSettingsControlPages,
  type ControlPage,
} from "../../../../shared/controlPages";
import {
  controlModules,
  type ControlModule,
} from "../../../../shared/controlNavigation";

export type WorkspaceCommand = {
  id: string;
  page: ControlPage;
  module: ControlModule;
  label: string;
  path: string;
  kind: "page" | "report" | "settings" | "create" | "tool";
  keywords: string[];
  action?: string;
};
export type WorkspaceCommandAccess = {
  pages: readonly ControlPage[];
  readOnly: boolean;
  role: string;
  canManageBookings: boolean;
};

// Search terms describe the existing screens; they never grant access to them.
const aliases: Partial<Record<ControlPage, string>> = {
  productOverview: "product overview dashboard catalog health completeness missing photo price menu printer categories revenue groups",
  products: "products items dishes inventory active inactive sale price categories tags revenue groups export bulk edit",
  productCategories: "product categories subcategory parent revenue group code series naming sequence",
  overview: "dashboard menu statistics products dishes",
  catalog:
    "products items dishes categories portions modifiers prices tags revenue groups bulk edit import sort",
  menus: "menu catalog categories submenus assign products QR ordering",
  appearance: "design theme colors fonts customer menu appearance branding",
  banners: "promotion advertising carousel images",
  qrDesigns: "QR code print design template",
  reports: "eMenu analytics scans visits traffic menu report",
  sellingOverview: "sales dashboard revenue KPI payments totals",
  cashierShiftOverview: "cashier shift dashboard cash float closing variance",
  posProfiles:
    "POS Profile register configuration default customer branch sale types cash float closing working day tax rule users printers document series telegram notification",
  tables: "restaurant tables groups floor plan layout QR code",
  documentSeries: "number naming sequence reset current invoice product code",
  revenueGroups: "product revenue group reporting classification",
  priceLists: "price lists rates pricing schedule normal rate",
  managePrices: "product prices bulk pricing portions",
  posSaleTypes:
    "sale type dine in takeaway take away pickup delivery general sale require table",
  posPaymentTypes: "payment methods cash bank QR on account FOC currency",
  currencyExchange: "currency exchange rate USD KHR dollar riel history",
  deliveryCompanies: "delivery company courier logo",
  printers: "receipt KOT kitchen label printer quantity assign products",
  posCustomers:
    "customer directory credit debt balance repayment invoice last visit spend",
  salesList:
    "sales bills invoices transactions receipts payments booking detail timeline print excel export columns",
  pendingSales: "pending open unclosed unpaid bills orders",
  tablePlan:
    "occupied vacant available restaurant table plan current orders floor layout",
  workingDays: "working days opening closing cash summary",
  cashierShifts: "cashier shifts cash floats closing counts variance reason",
  orders: "online orders QR orders delivery status",
  employeeAttendance: "staff attendance check in check out late early shifts present absent day off",
  employeeShiftAssignments: "employee staff shift assignment weekly schedule roster branch weekdays effective dates",
  employeeLeaveRequests: "staff leave requests approve reject time off",
  employeeShiftSettings: "employee shift template afternoon night overnight branch",
  employeeSpaCommissionRates: "spa massage staff pay commission overtime rates duration branch",
  employeeLeaveTypes: "employee leave type options settings",
  users:
    "users staff members permissions access branch grants void bills currency exchange",
  business: "business information currency tax logo address contacts settings",
  branches: "branches locations address opening hours",
  tags: "tags labels chips colors products customers sales",
  telegramNotifications: "telegram bot token chat id notifications alerts",
};
const settingsPages = new Set<ControlPage>([
  ...employeeSettingsControlPages,
  "users",
  "business",
  "tags",
  "branches",
  "appearance",
  "posProfiles",
  "documentSeries",
  "revenueGroups",
  "deliveryCompanies",
  "posSaleTypes",
  "posPaymentTypes",
  "currencyExchange",
  "printers",
  "priceLists",
  "managePrices",
  "telegramNotifications",
  "qrDesigns",
  "banners",
  "tables",
]);
const bookingCommands = [
  [
    "overview",
    "Booking Overview",
    "ទិដ្ឋភាពទូទៅនៃការកក់",
    "page",
    "dashboard arrivals guests",
  ],
  ["list", "Booking List", "បញ្ជីការកក់", "page", "reservations guests customer"],
  [
    "calendar",
    "Booking Calendar",
    "ប្រតិទិនកក់",
    "page",
    "schedule timeline availability",
  ],
  [
    "tables",
    "Booking Table Plan",
    "ប្លង់តុកក់",
    "page",
    "floor layout seating occupancy",
  ],
  [
    "reports",
    "Booking Reports",
    "របាយការណ៍កក់",
    "report",
    "transactions arrivals outcomes export",
  ],
  [
    "settings",
    "Booking Settings",
    "ការកំណត់ការកក់",
    "settings",
    "opening hours slots capacity status colors",
  ],
] as const;

// Selecting an action only opens the existing editor or dialog.
export const workspaceActionDefinitions = [
  ["new-product", "products", "New product", "បន្ថែមផលិតផល", "create"],
  [
    "new-category",
    "productCategories",
    "New product category",
    "បន្ថែមប្រភេទផលិតផល",
    "create",
  ],
  ["new-menu", "menus", "New menu", "បន្ថែមម៉ឺនុយ", "create"],
  [
    "new-revenue-group",
    "revenueGroups",
    "New revenue group",
    "បន្ថែមក្រុមចំណូល",
    "create",
  ],
  ["new-price-list", "priceLists", "New price list", "បន្ថែមបញ្ជីតម្លៃ", "create"],
  [
    "new-banner",
    "banners",
    "New promotion banner",
    "បន្ថែមបដាផ្សព្វផ្សាយ",
    "create",
  ],
  ["new-qr-design", "qrDesigns", "New QR design", "បន្ថែមគំរូ QR", "create"],
  ["new-sale", "salesList", "New sale", "បន្ថែមការលក់", "create"],
  ["new-customer", "posCustomers", "New customer", "បន្ថែមអតិថិជន", "create"],
  ["new-booking", "bookings", "New booking", "បន្ថែមការកក់", "create"],
  [
    "new-pos-profile",
    "posProfiles",
    "New POS Profile",
    "បន្ថែម POS Profile",
    "create",
  ],
  [
    "new-document-series",
    "documentSeries",
    "New document series",
    "បន្ថែមស៊េរីឯកសារ",
    "create",
  ],
  [
    "new-sale-type",
    "posSaleTypes",
    "New sale type",
    "បន្ថែមប្រភេទការលក់",
    "create",
  ],
  [
    "new-payment-type",
    "posPaymentTypes",
    "New payment type",
    "បន្ថែមប្រភេទការទូទាត់",
    "create",
  ],
  [
    "new-delivery-company",
    "deliveryCompanies",
    "New delivery company",
    "បន្ថែមក្រុមហ៊ុនដឹកជញ្ជូន",
    "create",
  ],
  ["new-printer", "printers", "New printer", "បន្ថែមម៉ាស៊ីនបោះពុម្ព", "create"],
  [
    "new-exchange-rate",
    "currencyExchange",
    "Add exchange rate",
    "បន្ថែមអត្រាប្ដូរប្រាក់",
    "create",
  ],
  ["new-table", "tables", "New table", "បន្ថែមតុ", "create"],
  ["new-table-group", "tables", "New table group", "បន្ថែមក្រុមតុ", "create"],
  ["new-user", "users", "New user", "បន្ថែមអ្នកប្រើប្រាស់", "create"],
  ["new-tag", "tags", "New tag", "បន្ថែមស្លាក", "create"],
  [
    "bulk-edit-products",
    "catalog",
    "Bulk edit product information",
    "កែប្រែព័ត៌មានផលិតផលច្រើន",
    "tool",
  ],
  [
    "sort-categories",
    "catalog",
    "Sort product categories",
    "តម្រៀបប្រភេទផលិតផល",
    "tool",
  ],
  ["sort-products", "catalog", "Sort products", "តម្រៀបផលិតផល", "tool"],
  [
    "sale-columns",
    "salesList",
    "Show / hide and reorder sale columns",
    "បង្ហាញ ឬលាក់ជួរឈរការលក់",
    "tool",
  ],
  [
    "export-sales",
    "salesList",
    "Export sales to Excel or CSV",
    "នាំចេញការលក់ជា Excel ឬ CSV",
    "tool",
  ],
] as const satisfies readonly (readonly [
  string,
  ControlPage,
  string,
  string,
  "create" | "tool",
])[];
export type WorkspaceAction = (typeof workspaceActionDefinitions)[number][0];

export function commandModule(page: ControlPage): ControlModule {
  return controlModules.find(
    (module) =>
      module.sections.some((section) =>
        (section as readonly ControlPage[]).includes(page),
      ) || (module.additionalPages as readonly ControlPage[]).includes(page),
  )!.id;
}

export function buildWorkspaceCommands(
  access: WorkspaceCommandAccess,
  translatePage: (page: ControlPage) => string = (page) =>
    controlPages[page].label,
  locale = "en",
): WorkspaceCommand[] {
  const allowed = new Set(access.pages);
  const commands: WorkspaceCommand[] = [];
  const orderedPages = [
    ...new Set<ControlPage>([
      ...controlModules.flatMap((module) => [
        ...module.sections.flat(),
        ...module.additionalPages,
      ]),
      ...controlPageIds,
    ]),
  ];
  for (const page of orderedPages) {
    if (!allowed.has(page)) continue;
    const module = commandModule(page);
    if (page === "bookings") {
      for (const [section, en, km, kind, keywords] of bookingCommands) {
        if (
          section === "settings" &&
          !["owner", "manager"].includes(access.role)
        )
          continue;
        commands.push({
          id: `bookings-${section}`,
          page,
          module,
          label: locale === "km" ? km : en,
          path: `/bookings/${section}`,
          kind,
          keywords: [en, km, "bookings reservations", keywords],
        });
      }
      continue;
    }
    commands.push({
      id: page,
      page,
      module,
      label: translatePage(page),
      path: controlPages[page].path,
      kind:
        page.toLowerCase().includes("report") ||
        page === "hourlySaleSummary" ||
        page === "topSaleReport" ||
        page === "paymentTypeBreakdown"
          ? "report"
          : settingsPages.has(page)
            ? "settings"
            : "page",
      keywords: [
        controlPages[page].label,
        aliases[page] || "",
        module,
        workspaceSearchText.km.modules[module],
      ],
    });
  }
  for (const [action, page, en, km, kind] of workspaceActionDefinitions) {
    if (
      !allowed.has(page) ||
      (access.readOnly &&
        action !== "sale-columns" &&
        action !== "export-sales")
    )
      continue;
    if (page === "bookings" && !access.canManageBookings) continue;
    commands.push({
      id: action,
      page,
      module: commandModule(page),
      label: locale === "km" ? km : en,
      path: page === "bookings" ? "/bookings/list" : controlPages[page].path,
      action,
      kind,
      keywords: [
        en,
        km,
        kind === "create" ? "new add create" : "tools",
        controlPages[page].label,
        aliases[page] || "",
      ],
    });
  }
  return commands;
}

export const workspaceSearchText = {
  en: {
    title: "Search workspace",
    recent: "Recently opened",
    suggested: "Suggestions",
    placeholder: "Find pages, reports, settings or new records…",
    empty: "No matching options",
    hint: "Try a page name or an action such as “new product”.",
    available: "Type to search all available pages and actions.",
    run: "to open",
    close: "to close",
    unavailable:
      "This action is currently unavailable. Check the page for details.",
    page: "Page",
    report: "Report",
    settings: "Settings",
    create: "New",
    tool: "Tool",
    search: "Search",
    modules: {
      menu: "Menu",
      products: "Product Management",
      service: "Services",
      selling: "Selling",
      employees: "Employee Management",
      business: "Business",
    },
  },
  km: {
    title: "ស្វែងរកក្នុងកម្មវិធី",
    recent: "បានបើកថ្មីៗ",
    suggested: "ជម្រើសណែនាំ",
    placeholder: "ស្វែងរកទំព័រ របាយការណ៍ ការកំណត់ ឬបង្កើតថ្មី…",
    empty: "រកមិនឃើញជម្រើស",
    hint: "សាកល្បងឈ្មោះទំព័រ ឬសកម្មភាពដូចជា «បន្ថែមផលិតផល»។",
    available: "វាយដើម្បីស្វែងរកទំព័រ និងសកម្មភាពដែលអាចប្រើបាន។",
    run: "ដើម្បីបើក",
    close: "ដើម្បីបិទ",
    unavailable: "សកម្មភាពនេះមិនអាចប្រើបានឥឡូវនេះទេ។ សូមពិនិត្យព័ត៌មាននៅទំព័រ។",
    page: "ទំព័រ",
    report: "របាយការណ៍",
    settings: "ការកំណត់",
    create: "បន្ថែម",
    tool: "ឧបករណ៍",
    search: "ស្វែងរក",
    modules: {
      menu: "ម៉ឺនុយ",
      products: "គ្រប់គ្រងផលិតផល",
      service: "សេវាកម្ម",
      selling: "ការលក់",
      employees: "គ្រប់គ្រងបុគ្គលិក",
      business: "អាជីវកម្ម",
    },
  },
};
