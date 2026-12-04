import type { BookingParty } from "./booking";

export type HostStatus =
  | "requested"
  | "confirmed"
  | "declined"
  | "cancelled"
  | "checked_in"
  | "checked_out"
  | "no_show";
export type BookingModifier = { groupId: string; id: string; name: string; price: number };
export type BookingModifierGroup = { id: string; name: string; required: boolean; multiple: boolean; options: BookingModifier[] };
export type QuoteLine = {
  menuId: string;
  menuName: string;
  productId: string;
  productName: string;
  portionId: string;
  portionName: string;
  unitPrice: number;
  basePrice?: number;
  priceOverride?: number | null;
  productCode?: string;
  unit?: string;
  discountMinor?: number;
  discountBps?: number;
  isFree?: boolean;
  modifiers?: BookingModifier[];
  currency: string;
  quantity: number;
  note: string;
};
export type HostBooking = BookingParty & {
  id: string;
  branchId: string;
  branchName: string;
  source: string;
  arrivalDate: string;
  arrivalTime: string;
  arrivalAt: string;
  guestName: string;
  guestPhone: string;
  status: HostStatus;
  revision: number;
  preference: string;
  preferenceText: string;
  note: string;
  internalNote: string;
  tableId: string | null;
  extraTables: string[];
  quote: QuoteLine[];
  estimateAt: string | null;
  releaseAt: string | null;
  checkedInAt: string | null;
  checkedOutAt: string | null;
  saleId: string | null;
  linkedSale?: BookingSaleReference | null;
  createdAt: string;
  tableConflict: boolean;
  termsText: string;
  termsAcceptedAt: string | null;
  checkinPending: boolean;
};
export type SaleBookingSummary = Pick<HostBooking, "id" | "status" | "arrivalDate" | "arrivalTime" | "pax">;
export const hostStatuses: HostStatus[] = [
  "requested",
  "confirmed",
  "checked_in",
  "checked_out",
  "no_show",
  "declined",
  "cancelled",
];
export type BookingArea = { id: string; name: string; layout: string | null };
export type BookingSaleReference = { id: string; document_number: string | null };
export type BookingTable = {
  id: string;
  label: string;
  groupId: string;
  occupied: number;
  openBills?: BookingSaleReference[];
};
export type BookingCatalogItem = QuoteLine & { modifierGroups: BookingModifierGroup[] };
export type OverviewBooking = Pick<HostBooking, "id" | "guestName" | "guestPhone" | "arrivalDate" | "arrivalTime" | "pax" | "status" | "branchName" | "createdAt">;
export type BookingOverview = {
  month: { bookings: number; checkedIn: number; noShows: number; cancelled: number };
  upcoming: OverviewBooking[];
  recent: OverviewBooking[];
};
export type BookingReportRow = {
  arrivalDate: string;
  status: HostStatus;
  bookings: number;
  guests: number;
  hasConflict: number;
};
export type BookingTransactionRow = Pick<
  HostBooking,
  "id" | "branchName" | "arrivalDate" | "arrivalTime" | "guestName" | "guestPhone" |
  "status" | "pax" | "adults" | "children" | "tableConflict"
>;
export type BookingTransactionPage = {
  report: BookingTransactionRow[];
  nextCursor?: string;
  revision?: string;
};
export type BookingResources = {
  tables: BookingTable[];
  groups: BookingArea[];
  catalog: BookingCatalogItem[];
  slotMinutes: number;
  hours?: { day: number; enabled: boolean; open: string; close: string }[];
};
