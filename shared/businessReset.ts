export const branchResetOptions = {
  orders: "Orders",
  sales: "POS sales",
  workingDays: "Working days",
  cashierShifts: "Cashier shifts",
  bookings: "Bookings",
  tables: "Tables",
  tableGroups: "Table groups",
  telegramLogs: "Telegram delivery logs",
  analytics: "Menu analytics",
} as const;

export const businessResetOptions = {
  orders: "Orders across all branches",
  sales: "POS sales across all branches",
  workingDays: "Working days across all branches",
  cashierShifts: "Cashier shifts across all branches",
  products: "Products",
  menus: "Menus",
  categories: "Categories",
  banners: "Promotional banners",
  qrDesigns: "Saved QR designs",
  telegramLogs: "Telegram delivery logs across all branches",
} as const;

export type ResetScope = "branch" | "business";
export type ResetProfile = { id: string; name: string; branchId: string };
export type ResetOptions = {
  branches: { id: string; name: string; slug: string }[];
  profiles: (ResetProfile & { isActive: number })[];
};
export type ResetBackup = {
  branch: { id: string; name: string };
  profile: ResetProfile | null;
  expiresAt: number;
  token: string | null;
  blockers: string[];
  tables: { name: string; backupOnly?: boolean; columns: string[]; rows: (string | number | null)[][] }[];
};
