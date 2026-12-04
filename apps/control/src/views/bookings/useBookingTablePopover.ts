import { nextTick, onBeforeUnmount, ref, watch, type Ref } from "vue";

export function useBookingTablePopover(mobile: Ref<boolean>) {
  const active = ref("");
  const pinned = ref(false);
  let timer: ReturnType<typeof setTimeout> | undefined;
  function stopTimer() {
    clearTimeout(timer);
  }
  function close() {
    stopTimer();
    active.value = "";
    pinned.value = false;
  }
  function enter(id: string, event: PointerEvent) {
    if (mobile.value || event.pointerType !== "mouse" || pinned.value) return;
    stopTimer();
    if (active.value !== id)
      timer = setTimeout(() => {
        active.value = id;
      }, 180);
  }
  function leave(event: PointerEvent) {
    if (mobile.value || event.pointerType !== "mouse" || pinned.value) return;
    stopTimer();
    timer = setTimeout(close, 250);
  }
  async function toggle(
    id: string,
    event: MouseEvent | KeyboardEvent,
    panelId: string,
  ) {
    stopTimer();
    if (active.value === id && pinned.value) return close();
    active.value = id;
    pinned.value = true;
    if (!mobile.value && event.detail === 0) {
      await nextTick();
      document.getElementById(panelId)?.focus();
    }
  }
  watch(mobile, close);
  onBeforeUnmount(stopTimer);
  return { mobile, active, pinned, close, enter, leave, toggle };
}
export type TablePopover = ReturnType<typeof useBookingTablePopover>;
