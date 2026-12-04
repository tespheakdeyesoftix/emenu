<script setup lang="ts">
import { ref, onBeforeUnmount } from "vue";
import { Button } from "frappe-ui";
import { useBookingText } from "./bookingLabels";
import type { ResizeEdge } from "./useBookingTimeline";

const props = defineProps<{
  edge: ResizeEdge;
  boundary: number;
  count: number;
}>();
const emit = defineEmits<{
  preview: [index: number, event: PointerEvent];
  finish: [index: number];
  cancel: [];
  choose: [];
}>();
const { t } = useBookingText();
const pointer = ref<number | null>(null);
let originX = 0;
let originBoundary = 0;
let width = 1;
let track: HTMLElement | null = null;
let scrollParent: HTMLElement | null = null;
let scrollStart = 0;
function begin(event: PointerEvent) {
  if (event.button !== 0 || pointer.value !== null) return;
  const handle = event.currentTarget as HTMLElement;
  track = handle.closest(".timeline-track");
  if (!track) return;
  scrollParent = track.closest(".timeline-viewport");
  width = track.getBoundingClientRect().width / props.count;
  if (width <= 0) return;
  pointer.value = event.pointerId;
  originX = event.clientX;
  originBoundary = props.boundary;
  scrollStart = scrollParent?.scrollLeft || 0;
  handle.setPointerCapture(event.pointerId);
  emit("preview", originBoundary, event);
}
function index(event: PointerEvent) {
  const delta =
    event.clientX - originX + (scrollParent?.scrollLeft || 0) - scrollStart;
  return Math.max(
    0,
    Math.min(props.count, originBoundary + Math.round(delta / width)),
  );
}
function preview(event: PointerEvent) {
  if (pointer.value !== event.pointerId) return;
  if (scrollParent) {
    const box = scrollParent.getBoundingClientRect();
    const left =
      track
        ?.closest(".table-line")
        ?.querySelector(".timeline-label")
        ?.getBoundingClientRect().right ?? box.left;
    if (event.clientX > box.right - 18) scrollParent.scrollLeft += 9;
    else if (event.clientX < left + 12) scrollParent.scrollLeft -= 9;
  }
  emit("preview", index(event), event);
}
function finish(event: PointerEvent) {
  if (pointer.value !== event.pointerId) return;
  pointer.value = null;
  if (Math.abs(event.clientX - originX) < 4 && index(event) === originBoundary)
    emit("choose");
  else emit("finish", index(event));
}
function cancel() {
  if (pointer.value !== null) {
    pointer.value = null;
    emit("cancel");
  }
}
onBeforeUnmount(cancel);
</script>
<template>
  <Button
    type="button"
    variant="ghost"
    class="resize-handle"
    :class="edge"
    :data-resize="edge"
    :aria-label="
      edge === 'start'
        ? t('Resize arrival time', 'កែម៉ោងមកដល់')
        : t('Resize departure time', 'កែម៉ោងចេញ')
    "
    :title="
      edge === 'start'
        ? t('Drag to change arrival time', 'អូសដើម្បីកែម៉ោងមកដល់')
        : t('Drag to change departure time', 'អូសដើម្បីកែម៉ោងចេញ')
    "
    @pointerdown.stop.prevent="begin"
    @pointermove.stop="preview"
    @pointerup.stop.prevent="finish"
    @pointercancel="cancel"
    @lostpointercapture="cancel"
    @click.stop="
      (e) => {
        if (!e.detail) emit('choose');
      }
    "
    @dragstart.prevent
    @keydown.left.stop.prevent="emit('finish', boundary - 1)"
    @keydown.right.stop.prevent="emit('finish', boundary + 1)"
    @keydown.esc.stop="cancel"
  >
    <span aria-hidden="true" class="grip"></span>
  </Button>
</template>
<style scoped>
.resize-handle {
  position: absolute;
  top: 0;
  bottom: 0;
  z-index: 1;
  width: 10px;
  height: 100%;
  min-width: 0;
  padding: 0 !important;
  border: 0;
  border-radius: 4px;
  background: transparent;
  cursor: ew-resize;
  pointer-events: auto;
  touch-action: none;
  user-select: none;
}
.resize-handle.start {
  left: 1px;
}
.resize-handle.end {
  right: 1px;
}
.grip {
  display: block;
  height: 15px;
  width: 2px;
  border-radius: 2px;
  background: currentColor;
  opacity: 0.45;
}
.resize-handle:hover .grip,
.resize-handle:focus-visible .grip,
.resize-handle:active .grip {
  opacity: 1;
}
@media (pointer: coarse) {
  .resize-handle {
    width: 15px;
  }
}
</style>
