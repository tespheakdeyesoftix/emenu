<script setup lang="ts">
import { useBookingColors, colorHex } from "./useBookingColors";
import { computed, onUnmounted, ref, useId, watch } from "vue";
import { Badge, Button, Popover } from "frappe-ui";
import { Armchair, CalendarClock, Clock3, Phone, Users } from "lucide-vue-next";
import type { HostBooking } from "../../../../../shared/bookingHost";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../utils/salesTable";
import type { BookingTimeRange } from "./bookingTimelineRange";
import { useBookingText } from "./bookingLabels";

const { bookingStatusThemes } = useBookingColors();
const props = defineProps<{
  booking: HostBooking;
  range: BookingTimeRange;
  tables: Map<string, string>;
  timezone: string;
  movable: boolean;
  mobile: boolean;
  dragging: boolean;
}>();
const emit = defineEmits<{ open: []; pick: [event: DragEvent] }>();
const { t, status } = useBookingText();
const preview = ref(false);
const nativeDrag = ref(true);
const infoId = useId();
function openBooking() {
  hide();
  emit("open");
}
let timer: ReturnType<typeof setTimeout> | undefined;
function show() {
  clearTimeout(timer);
  if (!props.mobile && !props.dragging) preview.value = true;
}
function leave() {
  clearTimeout(timer);
  timer = setTimeout(() => {
    preview.value = false;
  }, 130);
}
function hide() {
  clearTimeout(timer);
  preview.value = false;
}
watch(() => props.dragging, hide);
onUnmounted(() => clearTimeout(timer));
const assigned = computed(() =>
  [props.booking.tableId, ...props.booking.extraTables]
    .filter((id): id is string => !!id)
    .map((id) => props.tables.get(id) ?? id)
    .join(", "),
);
</script>

<template>
  <Popover
    trigger="manual"
    :open="preview && !dragging && !mobile"
    :auto-focus="false"
    arrow
    side="top"
    :offset="5"
    @update:open="
      (value) => {
        if (!value) hide();
      }
    "
  >
    <template #trigger>
      <Button
        type="button"
        variant="ghost"
        class="timeline-event"
        :data-status="booking.status"
        :style="{
          '--event-line': colorHex[bookingStatusThemes[booking.status]],
        }"
        :data-booking="booking.id"
        :draggable="movable && (!mobile || nativeDrag)"
        @pointerdown="nativeDrag = $event.pointerType !== 'touch'"
        :aria-describedby="preview ? infoId : undefined"
        :aria-label="
          [
            booking.guestName || booking.guestPhone,
            t('Arrival time', 'ម៉ោងមកដល់') + ' ' + range.arrival,
            t('Estimated departure time', 'ម៉ោងចេញប៉ាន់ស្មាន') +
              ' ' +
              (range.departure || t('No estimate', 'មិនទាន់កំណត់')),
            range.departureDate,
            booking.pax + ' ' + t('guests', 'នាក់'),
            status(booking.status),
            assigned,
          ]
            .filter(Boolean)
            .join(' · ')
        "
        @pointerenter="
          (event) => {
            if (event.pointerType !== 'touch') show();
          }
        "
        @pointerleave="leave"
        @focus="show"
        @blur="hide"
        @keydown.esc.stop="hide"
        @keydown.enter.stop.prevent="!$event.repeat && openBooking()"
        @keydown.space.stop.prevent="!$event.repeat && openBooking()"
        @dragstart="
          (event) => {
            hide();
            emit('pick', event);
          }
        "
        @click="openBooking"
      >
        <span class="event-text">
          <span class="guest-line">
            <strong class="truncate">{{
              booking.guestName || booking.guestPhone
            }}</strong>
            <span class="guest-count"
              ><Users :size="11" aria-hidden="true" />{{ booking.pax }}</span
            >
          </span>
          <span class="event-range">
            <time :datetime="range.arrival">{{ range.arrival }}</time>
            <span class="event-end"
              ><span aria-hidden="true" class="event-arrow">→</span>
              <time v-if="range.departure" :datetime="range.departure"
                >{{ range.departure
                }}<sup v-if="range.daysLater" :title="range.departureDate"
                  >+{{ range.daysLater }}</sup
                ></time
              >
              <span v-else class="no-estimate">{{
                t("No est.", "មិនកំណត់")
              }}</span>
            </span>
          </span>
        </span>
      </Button>
    </template>
    <article
      :id="infoId"
      class="timeline-preview w-64 max-w-[80vw] p-3"
      @pointerenter="show"
      @pointerleave="leave"
    >
      <header class="mb-2 flex items-start justify-between gap-2">
        <strong
          class="min-w-0 break-words text-base-semibold text-ink-gray-9"
          >{{ booking.guestName || booking.guestPhone }}</strong
        >
        <Badge
          class="shrink-0"
          size="sm"
          :theme="bookingStatusThemes[booking.status]"
          :label="status(booking.status)"
        />
      </header>
      <div class="grid gap-2 text-sm text-ink-gray-7">
        <p>
          <CalendarClock />{{ formatBusinessDate(booking.arrivalDate) }} ·
          {{ booking.arrivalTime }}
        </p>
        <p><Users />{{ booking.pax }} {{ t("guests", "នាក់") }}</p>
        <p><Armchair />{{ assigned || t("Unassigned", "មិនទាន់មានតុ") }}</p>
        <p v-if="booking.estimateAt">
          <Clock3 />{{ t("Est. departure", "ពេលចេញប៉ាន់ស្មាន") }} ·
          {{ formatSaleTimestamp(booking.estimateAt, timezone) }}
        </p>
        <p v-if="booking.guestPhone"><Phone />{{ booking.guestPhone }}</p>
      </div>
      <p
        v-if="booking.note"
        class="mt-2 line-clamp-3 break-words border-t border-outline-gray-1 pt-2 text-sm text-ink-gray-6"
      >
        {{ booking.note }}
      </p>
    </article>
  </Popover>
</template>

<style scoped>
.timeline-event {
  --event-fill: color-mix(in srgb, var(--event-line) 8%, white);
  --event-ink: color-mix(in srgb, var(--event-line) 70%, black);
  --event-line: #5998dd;
  pointer-events: auto;
  width: calc(100% - 4px);
  min-width: 0;
  height: 40px;
  margin-inline: 2px;
  justify-content: flex-start;
  text-align: start;
  overflow: hidden;
  border: 1px solid color-mix(in srgb, var(--event-line) 30%, transparent);
  border-inline-start: 3px solid var(--event-line);
  border-radius: 6px;
  color: var(--event-ink);
  background: var(--event-fill);
  padding: 0 6px;
}
.timeline-event[draggable="true"] {
  cursor: grab;
}
.timeline-event[draggable="true"]:active {
  cursor: grabbing;
}
.timeline-event:hover,
.timeline-event:focus-visible {
  background: var(--event-fill);
  box-shadow: inset 0 0 0 1px var(--event-line);
}
.timeline-event :deep(> span) {
  width: 100%;
  min-width: 0;
}
.event-text {
  display: grid;
  gap: 2px;
  min-width: 0;
  line-height: 1.15;
}
.guest-line,
.guest-count,
.event-range,
.event-end {
  display: flex;
  align-items: center;
  min-width: 0;
}
.guest-line {
  gap: 6px;
  justify-content: space-between;
}
.guest-count {
  gap: 2px;
  flex: none;
  font-size: 11px;
}
.event-range {
  gap: 4px;
  font-size: 12px;
  font-variant-numeric: tabular-nums;
  white-space: nowrap;
}
.event-end {
  gap: 4px;
}
.event-arrow,
.no-estimate {
  opacity: 0.8;
}
.event-range sup {
  font-size: 9px;
}
@container (max-width:115px) {
  .timeline-event {
    height: 52px;
  }
  .guest-count {
    display: none;
  }
  .event-range {
    display: grid;
    gap: 1px;
    font-size: 11px;
    line-height: 1.1;
  }
  .event-end {
    gap: 2px;
  }
}
@container (max-width: 90px) {
  .event-text {
    position: relative;
  }
  .event-text:has(sup) .guest-line {
    padding-inline-end: 1rem;
  }
  .event-range sup {
    position: absolute;
    top: 0;
    right: 0;
    line-height: 1.2;
  }
  .event-arrow {
    display: none;
  }
}
.timeline-preview div > p {
  display: flex;
  align-items: center;
  gap: 0.5rem;
  margin: 0;
  overflow-wrap: anywhere;
}
.timeline-preview div > p svg {
  width: 14px;
  height: 14px;
  flex-shrink: 0;
}
</style>
