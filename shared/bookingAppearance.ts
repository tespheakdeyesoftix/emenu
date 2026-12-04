import type { HostStatus } from "./bookingHost";

export const bookingColorChoices = [
  "blue",
  "green",
  "violet",
  "amber",
  "red",
  "gray",
] as const;
export type BookingColor = (typeof bookingColorChoices)[number];
export const defaultBookingColors = {
  booking: {
    requested: "blue",
    confirmed: "green",
    checked_in: "violet",
    checked_out: "gray",
    cancelled: "red",
    declined: "red",
    no_show: "amber",
  } satisfies Record<HostStatus, BookingColor>,
  table: { available: "green", booked: "violet", occupied: "blue" },
} as const;
export type BookingColors = {
  -readonly [G in keyof typeof defaultBookingColors]: {
    -readonly [K in keyof (typeof defaultBookingColors)[G]]: BookingColor;
  };
};
export type ColorOverrides = {
  [G in keyof BookingColors]?: Partial<BookingColors[G]>;
};

const object = (value: unknown): value is Record<string, unknown> =>
  !!value && typeof value === "object" && !Array.isArray(value);
export function validColorOverrides(value: unknown): value is ColorOverrides {
  if (!object(value)) return false;
  return Object.entries(value).every(
    ([group, entries]) =>
      (group === "booking" || group === "table") &&
      object(entries) &&
      Object.entries(entries).every(
        ([key, color]) =>
          Object.hasOwn(defaultBookingColors[group], key) &&
          bookingColorChoices.some((option) => option === color),
      ),
  );
}
export function resolveBookingColors(
  overrides: ColorOverrides = {},
): BookingColors {
  return {
    booking: { ...defaultBookingColors.booking, ...overrides.booking },
    table: { ...defaultBookingColors.table, ...overrides.table },
  };
}
export function bookingColorOverrides(colors: BookingColors): ColorOverrides {
  const changes: ColorOverrides = {};
  for (const group of ["booking", "table"] as const) {
    const entries = Object.entries(colors[group]).filter(
      ([key, color]) =>
        color !==
        (defaultBookingColors[group] as Record<string, BookingColor>)[key],
    );
    if (entries.length) changes[group] = Object.fromEntries(entries);
  }
  return changes;
}
export function storedBookingColors(json: string | null): ColorOverrides {
  const colors: unknown = JSON.parse(json ?? "{}").statusColors;
  return validColorOverrides(colors) ? colors : {};
}
