import { ref, watch } from "vue";

// Store display options only. Booking data and branch access always come from the workspace.
export function useBookingViewPreference<T extends string>(
  name: string,
  choices: readonly T[],
  fallback: T,
) {
  const key = "emenu.control.bookings." + name;
  let initial = fallback;
  try {
    const saved = localStorage.getItem(key);
    initial = choices.find((choice) => choice === saved) ?? fallback;
  } catch {
    // Storage can be unavailable in a restricted browser.
  }
  const value = ref<T>(initial);
  watch(
    value,
    (choice) => {
      try {
        localStorage.setItem(key, choice);
      } catch {
        // The current session can still switch views.
      }
    },
    { flush: "sync" },
  );
  return value;
}
