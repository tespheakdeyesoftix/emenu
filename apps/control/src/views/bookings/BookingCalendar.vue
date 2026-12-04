<script setup lang="ts">
import { useBookingColors, colorHex } from "./useBookingColors";
import { computed, ref, watch } from "vue";
import { Button, DatePicker, Select, TabButtons } from "frappe-ui";
import { CalendarDays, GanttChart } from "lucide-vue-next";
import { addBookingDays } from "../../../../../shared/booking";
import { useBookingViewPreference } from "./useBookingViewPreference";
import { useDebouncedBookingControl } from "./useDebouncedBookingControl";
import { Calendar, type CalendarEvent } from "frappe-ui/experimental";
import { formatBusinessDate } from "../../utils/salesTable";
import { type Workspace } from "./useBookings";
import { useBookingText } from "./bookingLabels";
import BookingCalendarFilters from "./BookingCalendarFilters.vue";
import type { HostStatus } from "../../../../../shared/bookingHost";
import BookingMonthGrid from "./BookingMonthGrid.vue";
import BookingTimeline from "./BookingTimeline.vue";
const { bookingStatusThemes } = useBookingColors();
const { w } = defineProps<{ w: Workspace }>();
const { t, status } = useBookingText();
const modes = ["Day", "Week", "Month", "Agenda"] as const;
const mode = useBookingViewPreference("calendar.mode", modes, "Month");
const timeline = computed(() => w.tab.value === "timeline");
const day = computed(() => w.date.value || w.today.value);
const dateChange = useDebouncedBookingControl<string>((next) => {
  w.date.value = next;
});
const serviceDate = computed(() => dateChange.pending.value ?? day.value);
watch([timeline, w.date], dateChange.cancel, { flush: "sync" });

function stepServiceDate(direction: -1 | 1) {
  const next = addBookingDays(serviceDate.value, direction);
  if (next === day.value) dateChange.cancel();
  else dateChange.schedule(next);
}
function setServiceDate(next: string | null) {
  if (!next) return;
  dateChange.cancel();
  w.date.value = next;
}
const modeNames: Record<string, string> = {
  Day: "ថ្ងៃ",
  Week: "សប្ដាហ៍",
  Month: "ខែ",
  Agenda: "របៀបវារៈ",
};
const calendar = ref<InstanceType<typeof Calendar>>();
const selected = ref("");
const calendarDate = computed(() => selected.value || w.today.value);
const monthTitle = computed(() =>
  new Intl.DateTimeFormat(t("en", "km"), {
    month: "long",
    year: "numeric",
    timeZone: "UTC",
  }).format(new Date(calendarDate.value + "T00:00Z")),
);
watch(
  calendar,
  (cal) => cal?.setCalendarDate(calendarDate.value + "T12:00:00"),
  {
    flush: "post",
  },
);

function jump(date: string | null) {
  if (!date) return;
  selected.value = date;
  calendar.value?.setCalendarDate(date + "T12:00:00");
}
function step(direction: -1 | 1) {
  if (mode.value === "Day" || mode.value === "Week") {
    jump(
      addBookingDays(
        calendarDate.value,
        direction * (mode.value === "Week" ? 7 : 1),
      ),
    );
    return;
  }
  const month = new Date(calendarDate.value.slice(0, 7) + "-01T00:00Z");
  month.setUTCMonth(month.getUTCMonth() + direction);
  jump(month.toISOString().slice(0, 10));
}
function changeMode(value: (typeof modes)[number]) {
  if (value === mode.value) return;
  mode.value = value;
  if (value !== "Month") calendar.value?.updateActiveView(value);
}

const statusFilter = ref<HostStatus | "">("");
const area = ref("");
watch(w.branch, () => {
  area.value = "";
});
watch(timeline, (active) => {
  if (
    active &&
    !["requested", "confirmed", "checked_in"].includes(statusFilter.value)
  )
    statusFilter.value = "";
});
function setPeriod(nextMode: string, date: string) {
  if (timeline.value) {
    setServiceDate(date);
    return;
  }
  const chosen = modes.find((value) => value === nextMode);
  if (chosen) changeMode(chosen);
  if (date !== calendarDate.value) jump(date);
}
const filtered = computed(() =>
  w.records.value.filter(
    (b) => !statusFilter.value || statusFilter.value === b.status,
  ),
);
const events = computed<CalendarEvent[]>(() =>
  filtered.value.map((b) => ({
    id: b.id,
    title:
      b.arrivalTime +
      " " +
      (b.guestName || b.guestPhone) +
      " · " +
      status(b.status),
    fromDate: b.arrivalDate,
    toDate: b.arrivalDate,
    fromTime: b.arrivalTime,
    toTime: b.arrivalTime,
    color: colorHex[bookingStatusThemes.value[b.status]],
  })),
);
function openEvent({ calendarEvent }: { calendarEvent: CalendarEvent }) {
  void w.open(String(calendarEvent.id));
}
function setRange(startDate: string, endDate: string) {
  if (
    startDate !== w.range.value.startDate ||
    endDate !== w.range.value.endDate
  )
    w.range.value = { startDate, endDate };
}
function range(v: {
  startDate: string;
  endDate: string;
  view: (typeof modes)[number];
}) {
  if (timeline.value || mode.value === "Month") return;
  mode.value = v.view;
  setRange(v.startDate, v.endDate);
  if (v.view === "Day" && calendar.value) selected.value = v.startDate;
}
</script>
<template>
  <section
    class="min-w-0 rounded-6 border border-outline-gray-2 bg-surface-base"
  >
    <header
      class="flex flex-wrap items-center justify-between gap-3 border-b border-outline-gray-1 px-3 py-3 sm:px-5"
    >
      <div class="calendar-layout flex flex-wrap items-center gap-2">
        <TabButtons
          v-model="w.tab.value"
          size="md"
          :aria-label="t('Calendar layout', 'ប្លង់ប្រតិទិន')"
          :options="[
            {
              value: 'month',
              label: t('Calendar', 'ប្រតិទិន'),
              iconLeft: CalendarDays,
            },
            {
              value: 'timeline',
              label: w.mobile.value
                ? t('Timeline', 'កាលវិភាគ')
                : t('Table timeline', 'កាលវិភាគតុ'),
              iconLeft: GanttChart,
            },
          ]"
        />
        <Select
          v-if="!w.mobile.value && w.branches.value.length > 1"
          variant="outline"
          :aria-label="t('Branch', 'សាខា')"
          :model-value="timeline ? w.branch.value : w.filters.branchId"
          :options="[
            ...(timeline
              ? []
              : [{ value: '', label: t('All branches', 'គ្រប់សាខា') }]),
            ...w.branches.value.map((b) => ({ value: b.id, label: b.name })),
          ]"
          @update:model-value="w.filters.branchId = String($event)"
        />
        <BookingCalendarFilters
          v-model:status="statusFilter"
          v-model:area="area"
          :w="w"
          :mode="mode"
          :calendar-day="calendarDate"
          :service-date="serviceDate"
          :modes="
            modes.map((value) => ({ value, label: t(value, modeNames[value]) }))
          "
          @period="setPeriod"
        />
      </div>
      <div
        v-if="timeline"
        class="service-date flex items-center gap-1"
        role="group"
        :aria-label="t('Service date', 'កាលបរិច្ឆេទ')"
      >
        <Button
          icon="lucide-chevron-left"
          variant="ghost"
          :aria-label="t('Previous day', 'ថ្ងៃមុន')"
          @click="stepServiceDate(-1)"
        />
        <DatePicker
          :model-value="serviceDate"
          :open-on-focus="false"
          format="DD/MM/YYYY"
          :clearable="false"
          @update:model-value="setServiceDate"
        >
          <template #trigger="{ open, setOpen }">
            <Button
              icon-left="lucide-calendar-days"
              variant="outline"
              :label="formatBusinessDate(serviceDate)"
              @click="setOpen(!open)"
            />
          </template>
        </DatePicker>
        <Button
          icon="lucide-chevron-right"
          variant="ghost"
          :aria-label="t('Next day', 'ថ្ងៃបន្ទាប់')"
          @click="stepServiceDate(1)"
        />
        <Button
          v-if="serviceDate !== w.today.value"
          variant="ghost"
          :label="t('Today', 'ថ្ងៃនេះ')"
          @click="setServiceDate(w.today.value)"
        />
      </div>
    </header>
    <div v-if="!timeline" class="min-w-0 p-3 sm:p-5">
      <div class="mb-2 flex flex-wrap items-center justify-between gap-2">
        <DatePicker
          :model-value="calendarDate"
          :open-on-focus="false"
          format="DD/MM/YYYY"
          :clearable="false"
          @update:model-value="jump"
        >
          <template #trigger="{ open, setOpen }">
            <Button
              variant="ghost"
              icon-right="lucide-chevron-down"
              :label="
                mode === 'Day'
                  ? formatBusinessDate(calendarDate)
                  : calendar?.currentMonthYear || monthTitle
              "
              @click="setOpen(!open)"
            />
          </template>
        </DatePicker>
        <div class="flex flex-wrap items-center gap-2">
          <div class="flex items-center gap-1">
            <Button
              variant="ghost"
              icon="lucide-chevron-left"
              :aria-label="t('Previous period', 'រយៈពេលមុន')"
              @click="step(-1)"
            />
            <Button
              variant="ghost"
              :label="t('Today', 'ថ្ងៃនេះ')"
              @click="jump(w.today.value)"
            />
            <Button
              variant="ghost"
              icon="lucide-chevron-right"
              :aria-label="t('Next period', 'រយៈពេលបន្ទាប់')"
              @click="step(1)"
            />
          </div>
          <div
            v-if="!w.mobile.value"
            class="flex flex-wrap gap-1"
            role="group"
            :aria-label="t('Calendar view', 'ទិដ្ឋភាពប្រតិទិន')"
          >
            <Button
              v-for="value in modes"
              :key="value"
              :aria-pressed="value === mode"
              :variant="value === mode ? 'subtle' : 'ghost'"
              :label="t(value, modeNames[value])"
              @click="changeMode(value)"
            />
          </div>
        </div>
      </div>
      <BookingMonthGrid
        v-if="mode === 'Month'"
        :w="w"
        :date="calendarDate"
        :records="filtered"
        @range="setRange"
      />
      <Calendar
        v-else
        ref="calendar"
        class="min-h-[32rem] min-w-0"
        :config="{
          defaultMode: mode,
          isEditMode: false,
          showIcon: false,
          enableShortcuts: false,
        }"
        :events="events"
        :on-click="openEvent"
        @range-change="range"
      >
        <template #header />
      </Calendar>
    </div>
    <BookingTimeline
      v-else
      :w="w"
      :area="area"
      :status-filter="statusFilter"
      :date-pending="dateChange.pending.value !== null"
    />
  </section>
</template>

<style scoped>
@media (max-width: 767px) {
  .calendar-layout,
  .service-date {
    width: 100%;
    justify-content: space-between;
    flex-wrap: nowrap;
  }
  .service-date {
    border-top: 1px solid var(--outline-gray-1);
    padding-top: 0.5rem;
  }
  .service-date :deep(button) {
    min-height: 40px;
  }
  .calendar-layout :deep(button) {
    min-height: 40px;
  }
}
@media (max-width: 370px) {
  .calendar-layout {
    flex-wrap: wrap;
    gap: 0.35rem;
  }
  .calendar-layout :deep([role="radio"] svg) {
    display: none;
  }
  .calendar-layout :deep(button) {
    padding-inline: 0.5rem;
  }
}
</style>
