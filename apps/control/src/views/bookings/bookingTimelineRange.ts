import type { HostBooking } from "../../../../../shared/bookingHost";
import { formatBusinessDate } from "../../utils/salesTable";

type Schedule = Pick<HostBooking, "arrivalDate" | "arrivalTime" | "estimateAt">;
export type BookingTimeRange = {
  arrival: string;
  departure: string;
  departureDate: string;
  daysLater: number;
};

export function createTimelineRangeFormatter(timeZone: string) {
  const clock = new Intl.DateTimeFormat("en-GB", {
    timeZone,
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  });
  const date = new Intl.DateTimeFormat("en-GB", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  });
  return (booking: Schedule, change?: Partial<Schedule>): BookingTimeRange => {
    const arrival = change?.arrivalTime ?? booking.arrivalTime;
    const arrivalDate = change?.arrivalDate ?? booking.arrivalDate;
    const estimate =
      change?.estimateAt === undefined ? booking.estimateAt : change.estimateAt;
    if (!estimate)
      return { arrival, departure: "", departureDate: "", daysLater: 0 };

    const instant = new Date(estimate);
    const endDate = date.format(instant);
    const departureDate =
      endDate === formatBusinessDate(arrivalDate) ? "" : endDate;
    const daysLater = departureDate
      ? Math.round(
          (Date.parse(endDate.split("/").reverse().join("-")) -
            Date.parse(arrivalDate)) /
            86_400_000,
        )
      : 0;
    return {
      arrival,
      departure: clock.format(instant),
      departureDate,
      daysLater,
    };
  };
}
