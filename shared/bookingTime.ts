import { validBookingDate } from "./booking";
export function localInstant(date: string, time: string, timezone: string) {
  if (!validBookingDate(date) || !/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(time))
    return null;
  const wall = Date.parse(date + "T" + time + ":00Z");
  const format = new Intl.DateTimeFormat("sv-SE", {
    timeZone: timezone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  });
  const local = (value: number) => format.format(value).replace(" ", "T");
  for (const day of [-1, 0, 1]) {
    const sample = wall + day * 86400000;
    const offset = Date.parse(local(sample) + ":00Z") - sample;
    if (local(wall - offset) === date + "T" + time)
      return new Date(wall - offset).toISOString();
  }
  return null;
}
