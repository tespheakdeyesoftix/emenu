import { computed, ref, watch } from "vue";
import { useAdminStore } from "../../../stores/admin";

export function useProductPreference(
  name: string,
  allowed: readonly string[],
  fallback: string,
) {
  const store = useAdminStore();
  const key = computed(
    () => `${name}-v1:${store.business.id}:${store.user.id}`,
  );
  function read() {
    try {
      const saved = localStorage.getItem(key.value);
      if (saved !== null && allowed.includes(saved)) return saved;
    } catch {
      // Preferences remain optional when browser storage is unavailable.
    }
    return fallback;
  }
  // Restore before the page's initial API request.
  const value = ref(read());
  watch([key, value], ([nextKey, nextValue], [previousKey]) => {
    if (nextKey !== previousKey) {
      value.value = read();
      return;
    }
    if (!allowed.includes(nextValue)) return;
    try {
      localStorage.setItem(nextKey, nextValue);
    } catch {
      // Keep the selected value for this session even if saving is blocked.
    }
  });
  return value;
}
