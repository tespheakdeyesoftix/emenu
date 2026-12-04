import type { HostBooking } from "./bookingHost";

export type BookingPrintBusiness = {
  name: string;
  phone?: string;
  email?: string;
  logoUrl?: string;
};

export type SharedBooking = {
  booking: Pick<
    HostBooking,
    | "id"
    | "status"
    | "branchName"
    | "arrivalDate"
    | "arrivalTime"
    | "estimateAt"
    | "pax"
    | "adults"
    | "children"
  >;
  business: { name: string };
  locale: "en" | "km";
  timezone: string;
};
export type BookingShare = {
  id: string;
  created_at: number;
  expires_at: number;
  locale: SharedBooking["locale"];
};
