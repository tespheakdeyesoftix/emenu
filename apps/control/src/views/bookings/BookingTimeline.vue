<script setup lang="ts">
import { useBookingColors } from "./useBookingColors";
import { computed, nextTick, onUnmounted, reactive, ref, toRef, watch } from "vue";
import { Alert, Badge, Button } from "frappe-ui";
import { Armchair, Layers3, Users } from "lucide-vue-next";
import { useBookingText } from "./bookingLabels";
import BookingTimelineTableSheet from "./BookingTimelineTableSheet.vue";
import BookingMoveConfirmation from "./BookingMoveConfirmation.vue";
import BookingTimelineEvent from "./BookingTimelineEvent.vue";
import BookingTimelineZoom from "./BookingTimelineZoom.vue";
import BookingTimelineRangePreview from "./BookingTimelineRangePreview.vue";
import { createTimelineRangeFormatter } from "./bookingTimelineRange";
import { useBookingSlotSelection } from "./useBookingSlotSelection";
import BookingResizeHandle from "./BookingResizeHandle.vue";
import {
  useBookingTimeline,
  type TimelineEntry,
  type BookingMove,
  type ResizeEdge,
} from "./useBookingTimeline";
import type { Workspace } from "./useBookings";

const { bookingStatusThemes } = useBookingColors();
const { w, area, statusFilter, datePending } = defineProps<{
  w: Workspace;
  area: string;
  statusFilter: string;
  datePending: boolean;
}>();
const { t, status } = useBookingText();
const timeline = useBookingTimeline(w, toRef(() => datePending));
const {
  slots,
  interval,
  timelineStep,
  gridPending,
  groups,
  entries,
  tableNames,
  selection,
  drag,
  dragPreview,
  target,
  day,
  startDrag,
  pendingMove,
  canResize,
  requestResize,
  chooseResize,
  resizeOptions,
  selectResizeBoundary,
  resizeProposal,
  cancelMove,
  confirmMove,
  saving,
  message,
  failure,
  editable,
  movable,
  selectionDraft,
  pick,
  destination,
  drop,
  clearDrag,
} = timeline;
const states = ["requested", "confirmed", "checked_in"] as const;
const gridStyle = computed(() => ({ "--slots": slots.value.length || 1 }));
function slotIndex(event: { clientX: number }, track: HTMLElement) {
  const rect = track.getBoundingClientRect();
  return Math.min(
    slots.value.length - 1,
    Math.max(
      0,
      Math.floor(
        ((event.clientX - rect.left) * slots.value.length) / rect.width,
      ),
    ),
  );
}
const gesturePoint = reactive({ x: 0, y: 0 });
function rememberPoint(event: { clientX: number; clientY: number }) {
  gesturePoint.x = event.clientX;
  gesturePoint.y = event.clientY;
}
const slotGesture = useBookingSlotSelection(timeline, slotIndex, rememberPoint);
function updateTarget(dest: ReturnType<typeof destination>) {
  if (dest?.row !== target.value?.row || dest?.index !== target.value?.index)
    target.value = dest;
}
function over(event: DragEvent, row: string) {
  if (!drag.value) return;
  rememberPoint(event);
  const index = slotIndex(event, event.currentTarget as HTMLElement);
  const dest = destination(row, index);
  updateTarget(dest);
  if (dest && event.dataTransfer) {
    event.preventDefault();
    event.dataTransfer.dropEffect = "move";
  }
}
const edges: ResizeEdge[] = ["start", "end"];
const resizePreview = ref<
  (TimelineEntry & { proposed?: BookingMove["proposed"] }) | null
>(null);
const formatRange = computed(() =>
  createTimelineRangeFormatter(w.timezone.value),
);
const storedRanges = computed(
  () =>
    new Map(
      w.records.value.map(
        (booking) => [booking.id, formatRange.value(booking)] as const,
      ),
    ),
);
const liveRange = computed(() => {
  const preview = resizePreview.value || dragPreview.value;
  return (
    preview && {
      id: preview.booking.id,
      range: formatRange.value(preview.booking, preview.proposed),
    }
  );
});
const createRange = computed(
  () => selectionDraft.value && formatRange.value(selectionDraft.value.seed),
);
function previewResize(
  entry: TimelineEntry,
  edge: ResizeEdge,
  boundary: number,
  event: PointerEvent,
) {
  rememberPoint(event);
  if (boundary === entry[edge]) {
    resizePreview.value = entry;
    return;
  }
  const previous = resizePreview.value;
  if (previous?.booking === entry.booking && previous[edge] === boundary)
    return;
  const proposal = resizeProposal(entry, edge, boundary);
  resizePreview.value = proposal && {
    booking: entry.booking,
    proposed: proposal.proposed,
    start: edge === "start" ? boundary : entry.start,
    end: edge === "end" ? boundary : entry.end,
  };
}
function resizeRange(entry: TimelineEntry) {
  const range =
    resizePreview.value?.booking.id === entry.booking.id
      ? resizePreview.value
      : entry;
  return range.start + 1 + " / " + (range.end + 1);
}
function finishResize(
  entry: TimelineEntry,
  edge: ResizeEdge,
  boundary: number,
) {
  resizePreview.value = null;
  requestResize(entry, edge, boundary);
}
const selectedTable = ref("");
watch([w.mobile, w.branch, day, interval, () => area], () => {
  slotGesture.reset();
  selectedTable.value = "";
  resizePreview.value = null;
  resetTouch();
});
const visibleGroups = computed(() =>
  groups.value.filter((group) => !area || group.id === area),
);
function rowEntries(row: string) {
  return (entries.value.get(row) || []).filter(
    (e) => !statusFilter || e.booking.status === statusFilter,
  );
}
// On a phone only a few slots fit. Start at the relevant service time once per day.
const viewport = ref<HTMLElement>();
const zoomBlocked = computed(
  () =>
    w.busy.value ||
    w.resourcesLoading.value ||
    saving.value ||
    !!drag.value ||
    !!selection.value ||
    !!resizePreview.value ||
    !!pendingMove.value,
);
watch(timelineStep, async () => {
  const el = viewport.value;
  const labels = el?.querySelectorAll(".time-label");
  const width = labels?.[0]?.getBoundingClientRect().width;
  const visibleTime = el && width
    ? labels?.[Math.floor(el.scrollLeft / width)]?.textContent?.trim()
    : undefined;
  await nextTick();
  if (!el || !visibleTime) return;
  const next = slots.value.findIndex((slot) => slot.time > visibleTime);
  const index = (next < 0 ? slots.value.length : next) - 1;
  const newWidth = el.querySelector(".time-label")?.getBoundingClientRect().width ?? 0;
  el.scrollLeft = Math.max(0, index) * newWidth;
});
let focusedService = "";
watch(
  [
    viewport,
    w.mobile,
    day,
    w.branch,
    w.busy,
    w.resourcesLoading,
    slots,
    entries,
  ],
  () => {
    const el = viewport.value;
    if (!w.mobile.value) {
      focusedService = "";
      return;
    }
    if (!el || w.busy.value || w.resourcesLoading.value || !slots.value.length)
      return;
    const key = w.branch.value + "/" + day.value;
    if (focusedService === key) return;
    const firstEntry = Math.min(
      ...Array.from(entries.value.values())
        .flat()
        .map((e) => e.start),
    );
    const now = w.anchor.value;
    const currentSlot = slots.value.reduce(
      (last, slot, i) =>
        slot.instant && Date.parse(slot.instant) <= now ? i : last,
      0,
    );
    const index =
      day.value === w.today.value
        ? Math.max(0, currentSlot)
        : Number.isFinite(firstEntry)
          ? firstEntry
          : 0;
    const cell = el.querySelector<HTMLElement>(".time-label");
    if (cell) {
      el.scrollLeft =
        Math.max(0, index - 1) * cell.getBoundingClientRect().width;
      focusedService = key;
    }
  },
  { flush: "post" },
);
let hold: ReturnType<typeof setTimeout> | undefined;
let origin: { x: number; y: number } | null = null;
let touchActive = false;
let suppressTapUntil = 0;
function resetTouch() {
  clearTimeout(hold);
  origin = null;
  if (touchActive) clearDrag();
  touchActive = false;
}
function touchStart(e: TouchEvent) {
  resetTouch();
  if (!w.mobile.value || e.touches.length !== 1) return;
  const button = (e.target as HTMLElement).closest<HTMLElement>(
    "[data-booking]",
  );
  const track = button?.closest<HTMLElement>(".timeline-track");
  const row = track?.closest<HTMLElement>("[data-row]")?.dataset.row;
  if (!button || !track || row === undefined) return;
  const entry = rowEntries(row).find(
    (item) => item.booking.id === button.dataset.booking,
  );
  if (!entry || !movable(entry.booking)) return;
  const finger = e.touches[0];
  origin = { x: finger.clientX, y: finger.clientY };
  const index = slotIndex(finger, track);
  hold = setTimeout(() => {
    rememberPoint(finger);
    startDrag(entry.booking, row, entry.start, index);
    touchActive = !!drag.value;
  }, 380);
}
function touchPosition(finger: Touch) {
  const track = document
    .elementFromPoint(finger.clientX, finger.clientY)
    ?.closest<HTMLElement>(".timeline-track");
  const row = track?.closest<HTMLElement>("[data-row]")?.dataset.row;
  return track && row !== undefined
    ? { row, index: slotIndex(finger, track) }
    : null;
}
function touchMove(e: TouchEvent) {
  if (e.touches.length !== 1) return resetTouch();
  const finger = e.touches[0];
  if (!touchActive) {
    if (
      origin &&
      Math.hypot(finger.clientX - origin.x, finger.clientY - origin.y) > 8
    )
      resetTouch();
    return;
  }
  e.preventDefault();
  rememberPoint(finger);
  const over = touchPosition(finger);
  updateTarget(over && destination(over.row, over.index));
}
function touchEnd(e: TouchEvent) {
  if (touchActive) {
    e.preventDefault();
    suppressTapUntil = performance.now() + 450;
    const pos = touchPosition(e.changedTouches[0]);
    if (pos) drop(pos.row, pos.index);
  }
  resetTouch();
}
function openBooking(id: string) {
  if (!datePending && performance.now() >= suppressTapUntil && !pendingMove.value)
    void w.open(id);
}
onUnmounted(resetTouch);
</script>

<template>
  <div class="timeline-shell min-w-0" :style="gridStyle">
    <div
      class="flex flex-wrap items-center justify-between gap-2 px-3 py-3 sm:px-5"
    >
      <div class="flex items-center gap-2">
        <Layers3 :size="15" class="text-ink-gray-5" aria-hidden="true" />
        <strong class="text-sm-semibold text-ink-gray-8">{{
          t("Table schedule", "កាលវិភាគតុ")
        }}</strong>
        <Badge size="sm" :label="String(tableNames.size)" />
      </div>
      <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
        <div class="flex flex-wrap items-center gap-1.5">
          <Badge
            v-for="s in states"
            :key="s"
            size="sm"
            :theme="bookingStatusThemes[s]"
            :label="status(s)"
          />
        </div>
        <BookingTimelineZoom :timeline="timeline" :blocked="zoomBlocked" />
      </div>
    </div>
    <div
      ref="viewport"
      class="timeline-viewport"
      :aria-label="t('Table timeline', 'កាលវិភាគតុ')"
      role="region"
      :aria-busy="gridPending || w.busy.value"
      @dragstart.capture="rememberPoint"
      @dragend="clearDrag"
      @touchstart.passive="touchStart"
      @touchmove="touchMove"
      @touchend="touchEnd"
      @touchcancel="resetTouch"
      @contextmenu="
        (e) => {
          if (
            w.mobile.value &&
            (e.target as HTMLElement).closest(
              '[data-booking],[data-slot-index]',
            )
          )
            e.preventDefault();
        }
      "
    >
      <div class="timeline-board">
        <div class="timeline-line timeline-axis">
          <div class="timeline-label axis-label">{{ t("Tables", "តុ") }}</div>
          <div class="timeline-columns">
            <div
              v-for="s in slots"
              :key="s.time"
              class="time-label"
              :class="{ closed: !s.open }"
            >
              {{ s.time }}
            </div>
          </div>
        </div>
        <template v-for="group in visibleGroups" :key="group.id">
          <div v-if="group.name" class="area-band">
            <div class="area-heading">
              <Layers3 :size="13" aria-hidden="true" /><strong
                class="truncate"
                >{{ group.name }}</strong
              ><span>{{ group.rows.length }}</span>
            </div>
          </div>
          <div
            v-for="row in group.rows"
            :key="row.id"
            class="timeline-line table-line"
            :data-row="row.id"
          >
            <div
              v-if="row.id && w.mobile.value"
              class="timeline-label table-sheet-trigger"
            >
              <Button
                type="button"
                variant="ghost"
                aria-haspopup="dialog"
                icon-right="lucide-chevron-right"
                :aria-label="t('View table', 'មើលតុ') + ' · ' + row.label"
                :disabled="datePending"
                @click="selectedTable = row.id"
                ><span class="truncate">{{ row.label }}</span></Button
              >
            </div>
            <div v-else class="timeline-label">
              <component
                v-if="!w.mobile.value || row.id"
                :is="row.id ? Armchair : Users"
                :size="15"
                aria-hidden="true"
              />
              <span class="truncate" :title="row.label">{{ row.label }}</span>
            </div>
            <div
              class="timeline-track"
              @dragover="over($event, row.id)"
              @dragleave="
                (event) => {
                  if (
                    !(event.currentTarget as HTMLElement).contains(
                      event.relatedTarget as Node | null,
                    )
                  )
                    target = null;
                }
              "
              @drop.prevent="
                drop(
                  row.id,
                  slotIndex($event, $event.currentTarget as HTMLElement),
                )
              "
            >
              <div
                class="timeline-columns slot-grid"
                @pointerdown="slotGesture.pointerDown($event, row.id)"
                @pointermove="slotGesture.pointerMove"
                @pointerup="slotGesture.pointerUp"
                @pointercancel="slotGesture.pointerCancel"
                @lostpointercapture="slotGesture.pointerCancel"
                @touchstart.stop.passive="
                  slotGesture.touchStart($event, row.id)
                "
                @touchmove.stop="slotGesture.touchMove"
                @touchend.stop="slotGesture.touchEnd"
                @touchcancel.stop="slotGesture.reset"
              >
                <Button
                  v-for="(s, i) in slots"
                  :key="s.time"
                  type="button"
                  variant="ghost"
                  class="slot"
                  :data-time="s.time"
                  :data-slot-index="i"
                  :aria-label="
                    [t('New booking', 'បង្កើតការកក់'), row.label, s.time].join(
                      ' · ',
                    )
                  "
                  :disabled="!s.open || !editable"
                  :class="{
                    closed: !s.open,
                    unavailable:
                      selection?.row === row.id && !!selectionDraft?.error,
                    chosen:
                      (target?.row === row.id && target.index === i) ||
                      (selection?.row === row.id &&
                        i >= Math.min(selection.index, selection.end) &&
                        i <= Math.max(selection.index, selection.end)),
                  }"
                  @click="slotGesture.click($event, row.id, i)"
                />
              </div>
              <div class="timeline-columns event-grid">
                <div
                  v-for="entry in rowEntries(row.id)"
                  :key="entry.booking.id"
                  class="event-cell"
                  :class="{
                    resizing: resizePreview?.booking.id === entry.booking.id,
                    'has-handles': canResize(entry, 'end'),
                  }"
                  :style="{ gridColumn: resizeRange(entry) }"
                >
                  <template v-for="edge in edges" :key="edge">
                    <BookingResizeHandle
                      v-if="canResize(entry, edge)"
                      :edge="edge"
                      :boundary="entry[edge]"
                      :count="slots.length"
                      @preview="
                        (index, event) =>
                          previewResize(entry, edge, index, event)
                      "
                      @cancel="resizePreview = null"
                      @choose="
                        resizePreview = null;
                        chooseResize(entry, edge);
                      "
                      @finish="finishResize(entry, edge, $event)"
                    />
                  </template>
                  <BookingTimelineEvent
                    :booking="entry.booking"
                    :range="
                      liveRange?.id === entry.booking.id
                        ? liveRange.range
                        : storedRanges.get(entry.booking.id)!
                    "
                    :tables="tableNames"
                    :timezone="w.timezone.value"
                    :movable="movable(entry.booking)"
                    :dragging="!!drag || !!resizePreview || !!pendingMove"
                    :mobile="w.mobile.value"
                    @open="openBooking(entry.booking.id)"
                    @pick="
                      (event) =>
                        pick(
                          event,
                          entry.booking,
                          row.id,
                          entry.start,
                          slotIndex(
                            event,
                            (
                              event.currentTarget as HTMLElement
                            ).closest<HTMLElement>('.timeline-track')!,
                          ),
                        )
                    "
                  />
                </div>
              </div>
            </div>
          </div>
        </template>
      </div>
    </div>
    <BookingTimelineRangePreview
      v-if="(createRange || liveRange) && !pendingMove"
      :range="createRange || liveRange!.range"
      :table="selectionDraft?.table"
      :error="selectionDraft?.error"
      :point="gesturePoint"
    />
    <BookingTimelineTableSheet
      v-if="w.mobile.value && selectedTable"
      :w="w"
      :day="day"
      :table-id="selectedTable"
      :bookings="
        (entries.get(selectedTable) || []).map((entry) => entry.booking)
      "
      @close="selectedTable = ''"
    />
    <BookingMoveConfirmation
      v-if="pendingMove"
      :move="pendingMove"
      :timezone="w.timezone.value"
      :options="resizeOptions"
      @select-boundary="selectResizeBoundary"
      :tables="tableNames"
      :saving="saving"
      @cancel="cancelMove"
      @confirm="confirmMove"
    />
    <Alert v-if="failure" theme="red" class="m-3" :title="failure" />
    <div
      v-else-if="message || saving"
      role="status"
      class="px-4 py-2 text-sm text-ink-gray-7"
    >
      {{ saving ? t("Moving booking…", "កំពុងផ្លាស់ទីការកក់…") : message }}
    </div>
    <div
      v-else-if="w.busy.value || w.resourcesLoading.value"
      role="status"
      class="px-4 py-2 text-sm text-ink-gray-6"
    >
      {{ t("Loading bookings…", "កំពុងផ្ទុកការកក់…") }}
    </div>
    <div
      v-else-if="w.canEditBranch(w.branch.value)"
      class="px-4 py-2 text-sm text-ink-gray-6"
    >
      {{
        w.mobile.value
          ? t(
              "Hold an empty slot and drag to book. Hold a booking to move it, or tap its edge to adjust the time.",
              "ចុចចន្លោះទំនេរឱ្យជាប់ រួចអូសដើម្បីកក់។ ចុចការកក់ឱ្យជាប់ដើម្បីផ្លាស់ទី ឬចុចគែមដើម្បីកែម៉ោង។",
            )
          : t(
              "Select empty slots to add a booking. Drag a booking to move it or drag either edge to change its time.",
              "ជ្រើសរើសចន្លោះពេលទំនេរដើម្បីបង្កើតការកក់។ អូសការកក់ដើម្បីផ្លាស់ទី ឬអូសគែមដើម្បីកែម៉ោង។",
            )
      }}
    </div>
  </div>
</template>

<style scoped>
.timeline-shell {
  --label-width: 10.5rem;
  --slot-width: 4.5rem;
}
.timeline-viewport {
  width: 100%;
  overflow: auto;
  max-height: min(76dvh, 64rem);
  border-block: 1px solid var(--outline-gray-1, #e4e6e8);
  overscroll-behavior: contain;
}
.timeline-board {
  min-width: calc(var(--label-width) + var(--slots) * var(--slot-width));
  width: 100%;
}
.timeline-line {
  display: grid;
  grid-template-columns: var(--label-width) minmax(0, 1fr);
}
.timeline-columns {
  display: grid;
  grid-template-columns: repeat(var(--slots), minmax(0, 1fr));
}
.timeline-axis {
  position: sticky;
  top: 0;
  z-index: 4;
  background: #f8f9fa;
}
.timeline-label,
.area-heading {
  position: sticky;
  left: 0;
  z-index: 2;
  display: flex;
  align-items: center;
  gap: 0.55rem;
  min-width: 0;
  padding-inline: 0.875rem;
}
.timeline-label {
  font-size: 0.875rem;
  font-weight: 550;
  color: #34404a;
  background: white;
  border-inline-end: 1px solid #dce1e5;
}
.timeline-label svg {
  flex: none;
  color: #79858e;
}
.axis-label {
  background: #f8f9fa;
}
.time-label {
  border-inline-end: 1px solid #e7eaec;
  padding: 0.6rem 0.45rem;
  text-align: start;
  font-size: 0.75rem;
  font-weight: 600;
  font-variant-numeric: tabular-nums;
  color: #53606d;
}
.timeline-axis,
.area-band,
.table-line {
  border-bottom: 1px solid #e7eaec;
}
.area-band,
.area-heading {
  background: #f3f5f6;
}
.area-heading {
  width: var(--label-width);
  box-sizing: border-box;
  min-height: 2rem;
  color: #56616a;
  font-size: 0.75rem;
}
.area-heading svg,
.area-heading span {
  flex-shrink: 0;
}
.area-heading span {
  color: #687582;
  font-variant-numeric: tabular-nums;
}
.timeline-track {
  position: relative;
  min-width: 0;
}
.slot-grid {
  position: absolute;
  inset: 0;
}
.slot {
  width: 100%;
  height: 100%;
  border-radius: 0;
  border-inline-end: 1px solid #edf0f2;
}
.slot:not(:disabled):hover {
  background: #f1f7ff;
}
.closed {
  background: repeating-linear-gradient(
    135deg,
    #f9fafb,
    #f9fafb 5px,
    #f2f4f6 5px,
    #f2f4f6 6px
  );
}
.slot.chosen {
  background: #d9eaff;
  box-shadow: inset 0 0 0 1px #5393d2;
}
.slot.chosen.unavailable {
  background: var(--surface-red-1, #fff1f1);
  box-shadow: inset 0 0 0 1px var(--outline-red-2, #e59b9b);
}
.event-grid {
  pointer-events: none;
  position: relative;
  align-items: center;
  align-content: center;
  grid-auto-flow: row dense;
  min-height: 50px;
  padding-block: 4px;
  row-gap: 3px;
}
.event-cell {
  container-type: inline-size;
  position: relative;
  min-width: 0;
}
.event-cell.has-handles :deep(.timeline-event) {
  padding-inline: 10px;
}
.event-cell.resizing :deep(.timeline-event) {
  outline: 2px dashed var(--ink-blue-5);
}
@media (max-width: 767px) {
  .table-sheet-trigger {
    padding: 0 !important;
  }
  .table-sheet-trigger :deep(button) {
    justify-content: space-between;
    width: 100%;
    height: 100%;
    padding: 0 0.55rem;
  }
  .timeline-viewport {
    max-height: 63dvh;
  }
  .event-grid {
    min-height: 48px;
  }
  .timeline-shell :deep(.timeline-event) {
    user-select: none;
    -webkit-touch-callout: none;
  }
  .timeline-shell {
    --label-width: 7rem;
    --slot-width: 4.25rem;
  }
  .timeline-label,
  .area-heading {
    padding-inline: 0.5rem;
  }
}
</style>
