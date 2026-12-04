import { bookingDateAt } from "../../../../../shared/booking";
import type {
  BookingTable,
  HostBooking,
} from "../../../../../shared/bookingHost";

export type TableState = "available" | "booked" | "occupied";
export type PlanTable = BookingTable & {
  state: TableState;
  current: HostBooking[];
  upcoming: HostBooking[];
  overdue: boolean;
  overlap: boolean;
};

export function bookingTableSchedule(
  table: BookingTable,
  reservations: HostBooking[],
  now: string,
  timezone: string,
  futureDay?: string,
): PlanTable {
  const current: HostBooking[] = [],
    upcoming: HostBooking[] = [];
  for (const booking of reservations) {
    if (futureDay) {
      if (booking.arrivalDate === futureDay) upcoming.push(booking);
      // Release is exclusive. A hold ending at local midnight belongs to the previous day.
      else if (
        booking.arrivalDate < futureDay &&
        (!booking.releaseAt ||
          bookingDateAt(Date.parse(booking.releaseAt) - 1, timezone) >=
            futureDay)
      )
        current.push(booking);
    } else if (
      booking.status === "checked_in" &&
      (booking.estimateAt || !booking.releaseAt || booking.releaseAt > now)
    ) {
      current.unshift(booking);
    } else if (booking.arrivalAt > now) upcoming.push(booking);
    else if (!booking.releaseAt || booking.releaseAt > now)
      current.push(booking);
  }
  const occupied = futureDay ? 0 : table.occupied;
  const seated = !futureDay && current.some((b) => b.status === "checked_in");
  const reserved = current.length > 0 || (!!futureDay && upcoming.length > 0);
  return {
    ...table,
    occupied,
    current,
    upcoming,
    state: occupied || seated ? "occupied" : reserved ? "booked" : "available",
    overdue:
      !!seated &&
      current.some(
        (b) =>
          b.status === "checked_in" && !!b.estimateAt && b.estimateAt < now,
      ),
    overlap: current.length > 1 || current.some((b) => b.tableConflict),
  };
}
