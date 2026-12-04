import { validBookingDate } from "../../../../../shared/booking";
import { localInstant } from "../../../../../shared/bookingTime";
import type { BookingResources } from "../../../../../shared/bookingHost";

type Window = { start: number; end: number };
function minutes(time: string) {
  return Number(time.slice(0, 2)) * 60 + Number(time.slice(3, 5));
}

export function openingWindows(
  date: string,
  hours: BookingResources["hours"],
): Window[] {
  if (!hours || !validBookingDate(date)) return [];
  const weekday = new Date(date + "T00:00Z").getUTCDay();
  const windows: Window[] = [];
  for (const offset of [-1, 0]) {
    const day = hours.find(
      (row) => row.enabled && row.day === (weekday + offset + 7) % 7,
    );
    if (!day || day.open === day.close) continue;
    const start = minutes(day.open) + offset * 1440;
    const end =
      minutes(day.close) + (offset + Number(day.close < day.open)) * 1440;
    if (end > 0 && start < 1440) windows.push({ start, end });
  }
  return windows;
}

export function isOpenAt(windows: Window[], time: string) {
  const minute = minutes(time);
  return windows.some(({ start, end }) => minute >= start && minute < end);
}

export function arrivalOptions(
  windows: Window[],
  interval: number,
  date: string,
  timezone: string,
) {
  const slots = new Set<string>();
  const step = Number.isInteger(interval) && interval > 0 ? interval : 30;
  for (const { start, end } of windows) {
    const first = start < 0 ? start + Math.ceil(-start / step) * step : start;
    // An overnight opening can end before the first regular slot after midnight.
    const startMinute = first < end ? first : Math.max(0, start);
    for (
      let minute = startMinute;
      minute < Math.min(end, 1440);
      minute += step
    ) {
      const time =
        String(Math.floor(minute / 60)).padStart(2, "0") +
        ":" +
        String(minute % 60).padStart(2, "0");
      if (localInstant(date, time, timezone)) slots.add(time);
    }
  }
  return [...slots].sort().map((value) => ({ value }));
}
