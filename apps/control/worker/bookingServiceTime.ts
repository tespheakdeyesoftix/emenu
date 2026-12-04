import { addBookingDays } from "../../../shared/booking";

export type ServiceHours = {
  day: number;
  enabled: boolean;
  open: string;
  close: string;
};

export { localInstant } from "../../../shared/bookingTime";
import { localInstant } from "../../../shared/bookingTime";
export function servicePeriod(
  hours: ServiceHours[],
  date: string,
  time: string,
  zone: string,
) {
  const wall = date + "T" + time;
  let lastOpeningDate: string | null = null;
  let serviceDate: string | null = null,
    next: string | null = null;
  for (let offset = -7; offset <= 7; offset++) {
    const day = addBookingDays(date, offset);
    const row = hours.find(
      (h) =>
        h.enabled &&
        h.day === new Date(day + "T00:00Z").getUTCDay() &&
        h.open !== h.close,
    );
    if (!row) continue;
    const start = day + "T" + row.open;
    const end =
      (row.close < row.open ? addBookingDays(day, 1) : day) + "T" + row.close;
    if (start <= wall) lastOpeningDate = day;
    if (start <= wall && wall < end) serviceDate = day;
    if (!next && start > wall) next = localInstant(day, row.open, zone);
  }
  return { serviceDate, next, lastOpeningDate };
}
