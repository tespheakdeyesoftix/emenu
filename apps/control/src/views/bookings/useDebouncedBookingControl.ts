import { onScopeDispose, shallowRef } from "vue";

export function useDebouncedBookingControl<T>(apply: (value: T) => void) {
  const pending = shallowRef<T | null>(null);
  let timer: ReturnType<typeof setTimeout> | undefined;

  function cancel() {
    clearTimeout(timer);
    timer = undefined;
    pending.value = null;
  }

  function flush() {
    const value = pending.value;
    cancel();
    if (value !== null) apply(value);
  }

  function schedule(value: T) {
    clearTimeout(timer);
    pending.value = value;
    timer = setTimeout(flush, 250);
  }

  onScopeDispose(cancel);
  return { pending, schedule, cancel, flush };
}
