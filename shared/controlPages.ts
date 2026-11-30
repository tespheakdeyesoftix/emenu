export const controlPages = {
  overview: { path: "/", label: "Overview" },
  users: { path: "/users", label: "Users" },
  business: { path: "/business", label: "Business information" },
  appearance: { path: "/appearance", label: "Menu appearance" },
  catalog: { path: "/catalog", label: "Product Catalog" },
  menus: { path: "/menus", label: "Menus" },
  priceLists: { path: "/price-lists", label: "Price lists" },
  managePrices: { path: "/manage-prices", label: "Manage prices" },
  sellingOverview: { path: "/selling", label: "Selling dashboard" },
  posProfiles: { path: "/selling/pos-profiles", label: "POS profile settings" },
  documentSeries: { path: "/selling/document-series", label: "Document series" },
  revenueGroups: { path: "/selling/revenue-groups", label: "Revenue groups" },
  deliveryCompanies: { path: "/selling/delivery-companies", label: "Delivery companies" },
  posSaleTypes: { path: "/selling/sale-types", label: "Sale types" },
  posPaymentTypes: { path: "/selling/payment-types", label: "Payment types" },
  printers: { path: "/selling/printers", label: "Printers" },
  posCustomers: { path: "/selling/customers", label: "Customers" },
  salesList: { path: "/selling/sales", label: "Sales list" },
  orders: { path: "/orders", label: "Orders" },
  bookings: { path: "/bookings", label: "Bookings" },
  telegramNotifications: { path: "/telegram-notifications", label: "Telegram notifications" },
  reports: { path: "/reports", label: "Reports" },
  tables: { path: "/tables", label: "Tables" },
  banners: { path: "/banners", label: "Promotional banners" },
  qrDesigns: { path: "/qr-designs", label: "QR designs" },
} as const;

export type ControlPage = keyof typeof controlPages;
export const controlPageIds = Object.keys(controlPages) as ControlPage[];

// These pages use the plan's POS setting instead of its menu feature list.
export const sellingControlPages: readonly ControlPage[] = [
  "sellingOverview", "posProfiles", "posSaleTypes", "deliveryCompanies", "revenueGroups", "posPaymentTypes", "printers", "posCustomers", "salesList", "documentSeries",
];

export const catalogReaderPages: ControlPage[] = [
  "overview", "appearance", "catalog", "managePrices", "banners",
];
export const priceListReaderPages: ControlPage[] = [
  "business", "catalog", "priceLists", "managePrices",
];
