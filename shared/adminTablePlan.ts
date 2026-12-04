export type TablePlanCurrency = "USD" | "KHR";
export type TablePlanAmount = {
  currency: TablePlanCurrency;
  amount_minor: number;
};
export type TablePlanBill = {
  id: string;
  table_id: string;
  document_number: string | null;
  status: "open" | "submitted" | "bill_requested";
  customer_name: string;
  profile_name: string;
  currency: TablePlanCurrency;
  total_minor: number;
  tip_minor: number;
  balance_minor?: number | null;
  guest_cover: number | null;
  created_at: string;
  item_quantity: number;
};
export type TablePlanStatus =
  "available" | "occupied" | "bill_requested" | "booked";
export type TablePlanTable = {
  id: string;
  group_id: string;
  branch_id: string;
  code: string;
  label: string;
  status: TablePlanStatus;
  served_count: number;
  sales: TablePlanBill[];
  booking_arrival_at: string | null;
  booking_pax: number | null;
};
export type TablePlanPlacement = {
  table_id: string;
  x: number;
  y: number;
  width: number;
  height: number;
  shape: "rectangle" | "rounded_rectangle" | "circle" | "oval";
  background_color?: string;
};
export type TablePlanLayout = {
  version: 1;
  canvas: {
    width: number;
    height: number;
    background?: string;
    image?: { id: string; width: number; height: number };
  };
  tables: TablePlanPlacement[];
};
export type TablePlanGroup = {
  id: string;
  branch_id: string;
  name: string;
  branch_name: string;
  layout: TablePlanLayout | null;
};
export type AdminTablePlan = {
  date: string;
  timezone: string;
  updated_at: string;
  branches: { id: string; name: string }[];
  groups: TablePlanGroup[];
  tables: TablePlanTable[];
  summary: {
    tables: number;
    occupied: number;
    available: number;
    booked: number;
    bill_requested: number;
    open_bills: number;
    served_count: number;
    outstanding: TablePlanAmount[];
    net_sales: TablePlanAmount[];
  };
};
