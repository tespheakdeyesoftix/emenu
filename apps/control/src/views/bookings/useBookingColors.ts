import {
  computed,
  inject,
  provide,
  ref,
  type InjectionKey,
  type Ref,
} from "vue";
import {
  resolveBookingColors,
  type BookingColor,
  type ColorOverrides,
} from "../../../../../shared/bookingAppearance";

const key: InjectionKey<Ref<ColorOverrides>> = Symbol("bookingColors");
export function provideBookingColors() {
  const overrides = ref<ColorOverrides>({});
  provide(key, overrides);
  return overrides;
}
export function useBookingColors() {
  const overrides = inject(key, undefined);
  const colors = computed(() => resolveBookingColors(overrides?.value));
  return {
    bookingStatusThemes: computed(() => colors.value.booking),
    tableThemes: computed(() => colors.value.table),
  };
}
export const colorHex: Record<BookingColor, string> = {
  blue: "#2563eb",
  green: "#059669",
  violet: "#7c3aed",
  amber: "#b76a07",
  red: "#b73535",
  gray: "#646b73",
};
export function tableColorStyle(color: BookingColor) {
  const hex = colorHex[color];
  return {
    "--plan-accent": hex,
    "--plan-ink": `color-mix(in srgb, ${hex} 72%, black)`,
    "--plan-wash": `color-mix(in srgb, ${hex} 7%, white)`,
    "--plan-border": `color-mix(in srgb, ${hex} 30%, white)`,
    "--plan-icon": `color-mix(in srgb, ${hex} 15%, white)`,
  };
}
