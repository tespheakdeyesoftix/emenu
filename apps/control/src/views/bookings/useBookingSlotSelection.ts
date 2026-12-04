import { onMounted, onBeforeUnmount, watch } from "vue";
import type { useBookingTimeline } from "./useBookingTimeline";

type Point = { clientX: number; clientY: number };
type Gesture = {
  row: string;
  start: number;
  grid: HTMLElement;
  track: HTMLElement;
  pointerId: number | null;
  origin: Point;
  point: Point;
  active: boolean;
};

export function useBookingSlotSelection(
  timeline: ReturnType<typeof useBookingTimeline>,
  slotAt: (point: Point, track: HTMLElement) => number,
  rememberPoint: (point: Point) => void,
) {
  let gesture: Gesture | null = null;
  let hold: ReturnType<typeof setTimeout> | undefined;
  let frame = 0;
  function reset() {
    clearTimeout(hold);
    cancelAnimationFrame(frame);
    frame = 0;
    const old = gesture;
    gesture = null;
    if (
      old &&
      old.pointerId !== null &&
      old.grid.hasPointerCapture(old.pointerId)
    )
      old.grid.releasePointerCapture(old.pointerId);
    timeline.selection.value = null;
  }
  function begin(
    event: Event,
    row: string,
    point: Point,
    pointerId: number | null,
  ) {
    const slot = (event.target as Element).closest<HTMLButtonElement>(
      "button[data-slot-index]",
    );
    const grid = event.currentTarget as HTMLElement;
    const track = grid.closest<HTMLElement>(".timeline-track");
    if (
      !slot ||
      slot.disabled ||
      !track ||
      !timeline.editable.value ||
      timeline.drag.value ||
      timeline.pendingMove.value
    )
      return false;
    reset();
    gesture = {
      row,
      start: Number(slot.dataset.slotIndex),
      grid,
      track,
      pointerId,
      origin: point,
      point,
      active: false,
    };
    return true;
  }
  function update(point: Point) {
    if (!gesture?.active) return;
    gesture.point = point;
    rememberPoint(point);
    if (
      document
        .elementFromPoint(point.clientX, point.clientY)
        ?.closest(".timeline-track") !== gesture.track
    ) {
      timeline.selection.value = null;
      return;
    }
    const end = slotAt(point, gesture.track);
    const current = timeline.selection.value;
    if (!current || current.end !== end)
      timeline.selection.value = {
        row: gesture.row,
        index: gesture.start,
        end,
      };
  }
  function activate() {
    if (!gesture) return;
    gesture.active = true;
    timeline.failure.value = timeline.message.value = "";
    update(gesture.point);
  }
  function pan() {
    frame = 0;
    if (!gesture?.active || !timeline.selection.value) return;
    const viewport = gesture.track.closest<HTMLElement>(".timeline-viewport");
    const label = gesture.track.previousElementSibling;
    if (!viewport || !label) return;
    const x = gesture.point.clientX;
    const direction =
      x > viewport.getBoundingClientRect().right - 18
        ? 1
        : x < label.getBoundingClientRect().right + 18
          ? -1
          : 0;
    if (!direction) return;
    const before = viewport.scrollLeft;
    viewport.scrollLeft += direction * 6;
    if (viewport.scrollLeft !== before) {
      update(gesture.point);
      frame = requestAnimationFrame(pan);
    }
  }
  function move(point: Point) {
    update(point);
    if (!frame) frame = requestAnimationFrame(pan);
  }
  function finish(point: Point) {
    update(point);
    timeline.openSelection();
    reset();
  }
  function pointerDown(event: PointerEvent, row: string) {
    if (event.pointerType === "touch" || !event.isPrimary || event.button !== 0)
      return;
    if (!begin(event, row, event, event.pointerId)) return;
    (event.currentTarget as HTMLElement).setPointerCapture(event.pointerId);
    activate();
  }
  function pointerMove(event: PointerEvent) {
    if (gesture?.pointerId === event.pointerId) move(event);
  }
  function pointerUp(event: PointerEvent) {
    if (gesture?.pointerId === event.pointerId) finish(event);
  }
  function pointerCancel(event: PointerEvent) {
    if (gesture?.pointerId === event.pointerId) reset();
  }
  function touchStart(event: TouchEvent, row: string) {
    if (event.touches.length !== 1) {
      reset();
      return;
    }
    if (begin(event, row, event.touches[0], null))
      hold = setTimeout(activate, 380);
  }
  function touchMove(event: TouchEvent) {
    if (!gesture || gesture.pointerId !== null) return;
    if (event.touches.length !== 1) {
      reset();
      return;
    }
    const point = event.touches[0];
    if (gesture.active) {
      event.preventDefault();
      move(point);
    } else if (
      Math.hypot(
        point.clientX - gesture.origin.clientX,
        point.clientY - gesture.origin.clientY,
      ) > 8
    )
      reset();
  }
  function touchEnd(event: TouchEvent) {
    if (!gesture || gesture.pointerId !== null) return;
    event.preventDefault();
    clearTimeout(hold);
    // A tap selects one slot. A hold followed by a drag selects a range.
    if (!gesture.active) activate();
    finish(event.changedTouches[0]);
  }
  function click(event: MouseEvent, row: string, index: number) {
    // Pointer and touch selection finish on release. Keyboard activation generates a zero-detail click.
    if (gesture || event.detail) return;
    timeline.selection.value = { row, index, end: index };
    timeline.openSelection();
  }
  function keyDown(event: KeyboardEvent) {
    if (gesture && event.key === "Escape") reset();
  }
  watch([timeline.day, timeline.editable], reset, { flush: "sync" });
  onMounted(() => {
    window.addEventListener("blur", reset);
    window.addEventListener("keydown", keyDown);
  });
  onBeforeUnmount(() => {
    window.removeEventListener("blur", reset);
    window.removeEventListener("keydown", keyDown);
    reset();
  });
  return {
    pointerDown,
    pointerMove,
    pointerUp,
    pointerCancel,
    touchStart,
    touchMove,
    touchEnd,
    click,
    reset,
  };
}
