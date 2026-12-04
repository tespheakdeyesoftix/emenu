<template>
  <Teleport to="body">
    <dialog
      ref="dialog"
      class="super-control-modal fixed inset-0 m-0 h-[100dvh] max-h-none w-screen max-w-none items-end justify-items-center border-0 bg-transparent p-0 backdrop:bg-black/40 backdrop:backdrop-blur-sm open:grid sm:items-center sm:p-5"
      :aria-labelledby="titleId"
      aria-modal="true"
      @cancel.prevent="requestClose"
      @keydown.tab="keepFocusInside"
      @click.self="requestClose"
    >
      <section
        v-if="open"
        class="flex max-h-[100dvh] w-full min-w-0 flex-col overflow-hidden rounded-t-[2rem] bg-white shadow-2xl sm:max-h-[calc(100dvh-2.5rem)] sm:rounded-[2rem]"
        :class="wide ? 'sm:max-w-4xl' : 'sm:max-w-lg'"
      >
        <header
          class="flex shrink-0 items-start justify-between gap-4 px-6 pb-5 pt-6 sm:px-7 sm:pt-7"
        >
          <div class="min-w-0">
            <p
              class="m-0 text-xs font-bold uppercase tracking-[.15em] text-black/35"
            >
              Super control
            </p>
            <h2
              :id="titleId"
              class="display m-0 mt-1 break-words text-2xl font-extrabold"
            >
              {{ title }}
            </h2>
          </div>
          <button
            type="button"
            class="grid size-9 shrink-0 place-items-center rounded-full bg-canvas disabled:opacity-50"
            aria-label="Close"
            :disabled="busy"
            @click="requestClose"
          >
            <X :size="18" />
          </button>
        </header>
        <div
          class="min-h-0 overflow-y-auto overscroll-contain px-6 pb-6 sm:px-7 sm:pb-7"
        >
          <slot />
        </div>
      </section>
    </dialog>
  </Teleport>
</template>

<script setup lang="ts">
import { nextTick, onBeforeUnmount, ref, useId, watch } from "vue";
import { X } from "lucide-vue-next";
const props = defineProps<{
  open: boolean;
  title: string;
  wide?: boolean;
  busy?: boolean;
}>();
const emit = defineEmits<{ close: [] }>();
const titleId = useId();
const dialog = ref<HTMLDialogElement>();
let trigger: HTMLElement | null = null;

function requestClose() {
  if (!props.busy) emit("close");
}

function keepFocusInside(event: KeyboardEvent) {
  const controls = Array.from(
    dialog.value?.querySelectorAll<HTMLElement>(
      "button, [href], input, select, textarea, [tabindex], summary",
    ) ?? [],
  ).filter(
    (element) =>
      element.tabIndex >= 0 &&
      !element.matches(":disabled") &&
      element.getClientRects().length,
  );
  const first = controls[0];
  const last = controls[controls.length - 1];
  const active = document.activeElement;
  if (!first) return event.preventDefault();
  if (
    event.shiftKey &&
    (active === first || !controls.includes(active as HTMLElement))
  ) {
    event.preventDefault();
    last.focus();
  } else if (
    !event.shiftKey &&
    (active === last || !controls.includes(active as HTMLElement))
  ) {
    event.preventDefault();
    first.focus();
  }
}

function close() {
  dialog.value?.close();
  if (trigger?.isConnected) trigger.focus({ preventScroll: true });
  trigger = null;
}

// Native modal dialogs keep focus inside, make the background inert, and stack
// nested confirmations above the branch dialog without sharing Escape events.
watch(
  () => props.open,
  async (open) => {
    if (!open) return close();
    await nextTick();
    if (!props.open || !dialog.value || dialog.value.open) return;
    trigger =
      document.activeElement instanceof HTMLElement
        ? document.activeElement
        : null;
    dialog.value.showModal();
  },
  { immediate: true, flush: "post" },
);
onBeforeUnmount(close);
</script>

<style>
body:has(.super-control-modal[open]) {
  overflow: hidden;
}
</style>
