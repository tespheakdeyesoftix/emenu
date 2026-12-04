<script setup lang="ts">
import { computed, onBeforeUnmount, ref, watch } from "vue";
import { Alert, Button } from "frappe-ui";
import { Plus } from "lucide-vue-next";
import type { HostBooking } from "../../../../../shared/bookingHost";
import { formatBusinessDate } from "../../utils/salesTable";
import { useBookingText } from "./bookingLabels";
import { useBookingColors, colorHex } from "./useBookingColors";
import { useBookingMonth } from "./useBookingMonth";
import type { Workspace } from "./useBookings";
import BookingDayBookings from "./BookingDayBookings.vue";
import BookingMoveConfirmation from "./BookingMoveConfirmation.vue";

const props = defineProps<{
  w: Workspace;
  date: string;
  records: HostBooking[];
}>();
const emit = defineEmits<{ range: [startDate: string, endDate: string] }>();
const { t, status } = useBookingText();
const { bookingStatusThemes } = useBookingColors();
const anchor = computed(() => props.date);
const records = computed(() => props.records);
const {
  startDrag,
  previewDrop,
  days,
  byDate,
  canCreate,
  create,
  picked,
  target,
  move,
  saving,
  error,
  movable,
  clearDrag,
  pick,
  over,
  leave,
  drop,
  cancel,
  confirm,
} = useBookingMonth(props.w, anchor, records);
const openedDay = ref("");
watch(
  days,
  (value) => {
    openedDay.value = "";
    emit("range", value[0], value[value.length - 1]);
  },
  { immediate: true },
);
const cells = computed(() =>
  days.value.map((date) => ({
    date,
    items: byDate.value.get(date) ?? [],
    bookable: canCreate(date),
  })),
);
const weekdays = computed(() => {
  const format = new Intl.DateTimeFormat(t("en", "km"), {
    weekday: props.w.mobile.value ? "narrow" : "short",
    timeZone: "UTC",
  });
  return Array.from({ length: 7 }, (_, i) =>
    format.format(Date.UTC(2026, 0, 4 + i)),
  );
});
const tableNames = computed(
  () =>
    new Map(
      props.w.resources.value.tables.map((table) => [table.id, table.label]),
    ),
);
const maxPerDay = 5;
let hold: ReturnType<typeof setTimeout> | undefined;
let touchOrigin: { x: number; y: number } | null = null;
let preventTap = false;
function resetTouch() {
  clearTimeout(hold);
  touchOrigin = null;
  clearDrag();
}
function holdBooking(event: TouchEvent, booking: HostBooking) {
  resetTouch();
  preventTap = false;
  if (event.touches.length !== 1 || !movable(booking)) return;
  const finger = event.touches[0];
  touchOrigin = { x: finger.clientX, y: finger.clientY };
  hold = setTimeout(() => startDrag(booking), 380);
}
function dateUnderFinger(finger: Touch) {
  return (
    document
      .elementFromPoint(finger.clientX, finger.clientY)
      ?.closest<HTMLElement>(".booking-month-day")?.dataset.date || ""
  );
}
function touchMove(event: TouchEvent) {
  if (!touchOrigin) return;
  if (event.touches.length !== 1) {
    resetTouch();
    return;
  }
  const finger = event.touches[0];
  if (picked.value) {
    event.preventDefault();
    previewDrop(dateUnderFinger(finger));
  } else if (
    Math.hypot(finger.clientX - touchOrigin.x, finger.clientY - touchOrigin.y) >
    8
  ) {
    resetTouch();
  }
}
function touchEnd(event: TouchEvent) {
  if (touchOrigin && picked.value) {
    event.preventDefault();
    preventTap = true;
    drop(dateUnderFinger(event.changedTouches[0]));
  }
  resetTouch();
}
function clickBooking(id: string) {
  if (!preventTap) open(id);
  preventTap = false;
}
onBeforeUnmount(resetTouch);
function open(id: string) {
  openedDay.value = "";
  void props.w.open(id);
}
</script>

<template>
  <div
    class="booking-month"
    @dragend="clearDrag"
    @touchmove="touchMove"
    @touchend="touchEnd"
    @touchcancel="resetTouch"
  >
    <div class="booking-month-weekdays" aria-hidden="true">
      <span v-for="(weekday, i) in weekdays" :key="i">{{ weekday }}</span>
    </div>
    <div class="booking-month-grid">
      <section
        v-for="cell in cells"
        :key="cell.date"
        :data-date="cell.date"
        :aria-label="formatBusinessDate(cell.date)"
        class="booking-month-day"
        :class="{
          outside: cell.date.slice(0, 7) !== date.slice(0, 7),
          target: target === cell.date,
          past: cell.date < w.today.value,
        }"
        @dragover="over($event, cell.date)"
        @dragleave="leave($event, cell.date)"
        @drop.prevent="drop(cell.date)"
      >
        <Button
          v-if="cell.bookable"
          variant="ghost"
          type="button"
          class="booking-month-create"
          :aria-label="
            t('New booking', 'បង្កើតការកក់') +
            ' · ' +
            formatBusinessDate(cell.date)
          "
          :title="t('New booking', 'បង្កើតការកក់')"
          @click="create(cell.date)"
        >
          <span class="booking-month-add" aria-hidden="true"
            ><Plus :size="14"
          /></span>
        </Button>
        <span
          class="booking-month-number"
          :class="{ today: cell.date === w.today.value }"
          :aria-current="cell.date === w.today.value ? 'date' : undefined"
          >{{ Number(cell.date.slice(-2)) }}</span
        >
        <div class="booking-month-events">
          <Button
            v-for="booking in cell.items.slice(0, maxPerDay)"
            :key="booking.id"
            variant="ghost"
            type="button"
            class="booking-month-event"
            :data-booking="booking.id"
            :class="{ picked: picked?.id === booking.id }"
            :style="{
              '--booking-event-color':
                colorHex[bookingStatusThemes[booking.status]],
            }"
            :draggable="movable(booking)"
            :title="
              booking.arrivalTime +
              ' · ' +
              (booking.guestName || booking.guestPhone) +
              ' · ' +
              status(booking.status)
            "
            :aria-label="
              booking.arrivalTime +
              ' · ' +
              (booking.guestName || booking.guestPhone) +
              ' · ' +
              status(booking.status)
            "
            @dragstart.stop="pick($event, booking)"
            @touchstart.passive="holdBooking($event, booking)"
            @contextmenu.prevent
            @click="clickBooking(booking.id)"
          >
            <span class="booking-month-event-label">
              <time>{{ booking.arrivalTime }}</time>
              <span class="booking-month-guest"
                >{{ booking.guestName || booking.guestPhone }} ·
                {{ status(booking.status) }}</span
              >
            </span>
          </Button>
          <Button
            v-if="cell.items.length > maxPerDay"
            variant="ghost"
            class="booking-month-more"
            :data-show-all="cell.date"
            :aria-label="
              t('Show all bookings', 'មើលការកក់ទាំងអស់') +
              ' · ' +
              formatBusinessDate(cell.date) +
              ' · ' +
              cell.items.length
            "
            @click="openedDay = cell.date"
          >
            <span class="booking-month-more-full"
              >{{ t("Show all", "មើលទាំងអស់") }} ({{ cell.items.length }})</span
            >
            <span class="booking-month-more-short"
              >+{{ cell.items.length - maxPerDay }}</span
            >
          </Button>
        </div>
      </section>
    </div>

    <Alert v-if="error && !move" class="mt-3" theme="red" :title="error" />
    <BookingDayBookings
      v-if="openedDay"
      :date="openedDay"
      :bookings="byDate.get(openedDay) ?? []"
      :mobile="w.mobile.value"
      @open="open"
      @close="openedDay = ''"
    />
    <BookingMoveConfirmation
      v-if="move"
      :move="move"
      :tables="tableNames"
      :saving="saving"
      :error="error"
      :hide-tables="true"
      :options="[]"
      :timezone="w.timezone.value"
      @cancel="cancel"
      @confirm="confirm"
    />
  </div>
</template>

<style scoped>
.booking-month-weekdays,
.booking-month-grid {
  display: grid;
  grid-template-columns: repeat(7, minmax(0, 1fr));
}
.booking-month-weekdays {
  text-align: center;
  color: var(--ink-gray-6);
  font-size: 12px;
  padding-block: 0.55rem;
}
.booking-month-grid {
  border: 1px solid var(--outline-gray-2);
  border-radius: 0.65rem;
  overflow: hidden;
}
.booking-month-day {
  display: grid;
  align-content: start;
  position: relative;
  gap: 0.2rem;
  min-height: 6rem;
  padding: 0.3rem;
  border-inline-end: 1px solid var(--outline-gray-1);
  border-bottom: 1px solid var(--outline-gray-1);
}
.booking-month-day:nth-child(7n) {
  border-inline-end: 0;
}
.booking-month-day:nth-last-child(-n + 7) {
  border-bottom: 0;
}
.booking-month-day.outside {
  background: var(--surface-gray-1);
}
.booking-month-day.target {
  background: var(--surface-blue-1);
  box-shadow: inset 0 0 0 2px #86a8f6;
}
.booking-month-create {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  border-radius: 0;
  cursor: pointer;
}
.booking-month-add {
  position: absolute;
  top: 0.3rem;
  inset-inline-start: 0.3rem;
  display: grid;
  place-items: center;
  width: 24px;
  height: 24px;
  border-radius: 0.4rem;
  color: var(--ink-gray-8);
  background: var(--surface-gray-2);
}
.booking-month-create:hover .booking-month-add,
.booking-month-create:focus-visible .booking-month-add {
  color: var(--ink-gray-2);
  background: var(--surface-gray-10);
}
.booking-month-create:hover {
  background: color-mix(in srgb, var(--surface-gray-3) 40%, transparent);
}
.booking-month-create:focus-visible {
  outline: 2px solid #386ecc;
  outline-offset: -2px;
}
.booking-month-number {
  pointer-events: none;
  position: relative;
  justify-self: end;
  display: grid;
  place-items: center;
  min-width: 24px;
  height: 24px;
  border-radius: 50%;
  color: var(--ink-gray-8);
  font-size: 12px;
}
.booking-month-day.past .booking-month-number {
  color: var(--ink-gray-5);
}
.booking-month-number.today {
  background: var(--surface-gray-10);
  color: var(--ink-gray-2);
}
.booking-month-events {
  display: grid;
  gap: 3px;
  pointer-events: none;
}
.booking-month-event,
.booking-month-more {
  pointer-events: auto;
  position: relative;
  min-width: 0;
  width: 100%;
  height: auto;
  min-height: 1.55rem;
}
.booking-month-event {
  justify-content: flex-start;
  padding: 0.2rem 0.35rem;
  border-inline-start: 2px solid var(--booking-event-color);
  background: color-mix(
    in srgb,
    var(--booking-event-color) 12%,
    var(--surface-base)
  );
}
.booking-month-event:hover {
  background: color-mix(
    in srgb,
    var(--booking-event-color) 23%,
    var(--surface-base)
  );
}
.booking-month-event[draggable="true"] {
  cursor: grab;
  user-select: none;
  -webkit-touch-callout: none;
}
.booking-month-event.picked {
  opacity: 0.55;
}
.booking-month-event-label {
  display: flex;
  gap: 0.3rem;
  min-width: 0;
  font-size: 12px;
}
.booking-month-event-label time {
  font-variant-numeric: tabular-nums;
  flex: none;
}
.booking-month-guest {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}
.booking-month-more {
  font-size: 11px;
}
.booking-month-more-short {
  display: none;
}
@media (max-width: 640px) {
  .booking-month-day {
    min-height: 4.25rem;
    padding: 0.15rem;
  }
  .booking-month-number {
    justify-self: end;
    min-width: 18px;
    height: 22px;
  }
  .booking-month-add {
    top: 0.15rem;
    inset-inline-start: 0.15rem;
    width: 15px;
    height: 22px;
  }
  .booking-month-add svg {
    width: 12px;
    height: 12px;
  }
  .booking-month-event {
    padding: 0.2rem 0.12rem;
    justify-content: center;
  }
  .booking-month-event-label {
    font-size: 10px;
  }
  .booking-month-guest,
  .booking-month-more-full {
    display: none;
  }
  .booking-month-more-short {
    display: inline;
  }
}
@media (max-width: 360px) {
  .booking-month-add {
    inset-inline-start: 1px;
    width: 12px;
  }
  .booking-month-number {
    min-width: 15px;
    font-size: 11px;
  }
}
</style>
