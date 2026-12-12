export const controlPages = {
  overview: { path: "/", label: "Overview" },
  users: { path: "/users", label: "Users and Permissions" },
  employeeOverview: { path: "/employees", label: "Employee Overview" },
  employees: { path: "/employees/list", label: "Employee List" },
  employeePayroll: { path: "/employees/payroll", label: "Payroll" },
  payrollSummaryReport: { path: "/employees/reports/payroll-summary", label: "Payroll Summary Report" },
  employeeCommissionSummaryReport: { path: "/employees/reports/commission-summary", label: "Employee Commission Summary Report" },
  employeeSalaryAdvances: { path: "/employees/salary-advances", label: "Advance Salary" },
  employeeSalaryComponents: { path: "/employees/settings/salary-components", label: "Salary Components" },
  employeeAttendance: { path: "/employees/attendance", label: "Attendance Record" },
  employeeShiftAssignments: { path: "/employees/attendance/shift-assignments", label: "Employee Shift Assignment" },
  employeeLeaveRequests: { path: "/employees/attendance/leave", label: "Leave Requests" },
  employeePositions: { path: "/employees/settings/positions", label: "Position" },
  employeeDepartments: { path: "/employees/settings/departments", label: "Department" },
  employeeEmploymentTypes: { path: "/employees/settings/employment-types", label: "Employment Type" },
  employeeSeparationReasons: { path: "/employees/settings/separation-reasons", label: "Separation Reason" },
  employeeShiftSettings: { path: "/employees/settings/shifts", label: "Shift Settings" },
  employeeSpaCommissionRates: { path: "/employees/settings/spa-commission-rates", label: "Spa Commission Rates" },
  employeeLeaveTypes: { path: "/employees/settings/leave-types", label: "Leave Types" },
  business: { path: "/business", label: "Business Information" },
  tags: { path: "/tags", label: "Tags" },
  branches: { path: "/business/branches", label: "Branches" },
  appearance: { path: "/appearance", label: "Menu Appearance" },
  catalog: { path: "/catalog", label: "Product Catalog" },
  products: { path: "/products", label: "Products" },
  productOverview: { path: "/products/overview", label: "Product Overview" },
  productCategories: { path: "/product-categories", label: "Category" },
  menus: { path: "/menus", label: "POS Menu" },
  priceLists: { path: "/price-lists", label: "Price lists" },
  managePrices: { path: "/manage-prices", label: "Manage prices" },
  sellingOverview: { path: "/selling", label: "Dashboard" },
  cashierShiftOverview: { path: "/selling/shift-overview", label: "Cashier Shift Overview" },
  posProfiles: { path: "/selling/pos-profiles", label: "POS profile settings" },
  documentSeries: { path: "/selling/document-series", label: "Document Series" },
  revenueGroups: { path: "/selling/revenue-groups", label: "Revenue Groups" },
  deliveryCompanies: { path: "/selling/delivery-companies", label: "Delivery Company" },
  posSaleTypes: { path: "/selling/sale-types", label: "Sale Types" },
  posPaymentTypes: { path: "/selling/payment-types", label: "Payment Types" },
  currencyExchange: { path: "/selling/currency-exchange", label: "Exchange Rates" },
  printers: { path: "/selling/printers", label: "Printers" },
  posCustomers: { path: "/selling/customers", label: "Customers" },
  salesList: { path: "/selling/sales", label: "Sales" },
  pendingSales: { path: "/selling/pending-sales", label: "Pending Sales" },
  tablePlan: { path: "/selling/table-plan", label: "Table Plan" },
  workingDays: { path: "/selling/working-days", label: "Working Days" },
  cashierShifts: { path: "/selling/cashier-shifts", label: "Cashier Shifts" },
  saleSummaryReport: { path: "/selling/reports/sale-summary", label: "Sale Summary Report" },
  saleTransactionReport: { path: "/selling/reports/sale-transaction", label: "Sale Transaction" },
  hourlySaleSummary: { path: "/selling/reports/hourly-sale-summary", label: "Hourly Sale Summary" },
  topSaleReport: { path: "/selling/reports/top-sale", label: "Top Sale Report" },
  paymentTypeBreakdown: { path: "/selling/reports/payment-type-breakdown", label: "Payment Type Breakdown Summary Report" },
  voidSaleReport: { path: "/selling/reports/void-sale", label: "Void Sale Report" },
  saleAnalyticsReport: { path: "/selling/reports/sale-analytics", label: "Sale Analytics Report" },
  orders: { path: "/orders", label: "Online Orders" },
  bookings: { path: "/bookings", label: "Bookings" },
  telegramNotifications: { path: "/telegram-notifications", label: "Telegram notifications" },
  reports: { path: "/reports", label: "Reports" },
  tables: { path: "/tables", label: "Table Management" },
  banners: { path: "/banners", label: "Promotion Banner" },
  qrDesigns: { path: "/qr-designs", label: "QR Designs" },
} as const;

export type ControlPage = keyof typeof controlPages;
export const controlPageIds = Object.keys(controlPages) as ControlPage[];

export const employeeSettingsControlPages: readonly ControlPage[] = [
  "employeePositions", "employeeDepartments", "employeeEmploymentTypes", "employeeSeparationReasons", "employeeShiftSettings", "employeeSpaCommissionRates", "employeeLeaveTypes", "employeeSalaryComponents",
];
export const employeeAttendanceControlPages = ["employeeAttendance", "employeeShiftAssignments", "employeeLeaveRequests"] as const;
export const employeeReportControlPages: readonly ControlPage[] = ["payrollSummaryReport", "employeeCommissionSummaryReport"];
export const employeeControlPages: readonly ControlPage[] = ["employeeOverview", "employees", "employeePayroll", "employeeSalaryAdvances", ...employeeReportControlPages, ...employeeAttendanceControlPages, ...employeeSettingsControlPages];

// These pages use the plan's POS setting instead of its menu feature list.
export const sellingControlPages: readonly ControlPage[] = [
  "workingDays", "cashierShifts", "cashierShiftOverview",
  "saleSummaryReport", "saleTransactionReport", "hourlySaleSummary", "topSaleReport", "paymentTypeBreakdown", "voidSaleReport", "saleAnalyticsReport",
  "sellingOverview", "posProfiles", "posSaleTypes", "deliveryCompanies", "revenueGroups", "posPaymentTypes", "currencyExchange", "printers", "posCustomers", "salesList", "pendingSales", "tablePlan", "documentSeries",
];

export const catalogReaderPages: ControlPage[] = [
  "overview", "appearance", "catalog", "products", "productCategories", "managePrices", "banners",
];
export const priceListReaderPages: ControlPage[] = [
  "business", "catalog", "products", "productCategories", "priceLists", "managePrices",
];
