<script setup lang="ts">
import { useBookingColors } from "./useBookingColors";
import { computed } from "vue";
import { Badge, Button } from "frappe-ui";
import { ArrowUpRight, CalendarClock, Clock3, ReceiptText, Users, X } from "lucide-vue-next";
import { saleReferenceLabel } from "../../utils/saleReference";
import { formatBusinessDate } from "../../utils/salesTable";
import { useBookingText } from "./bookingLabels";
import BookingNewButton from "./BookingNewButton.vue";
import { useTableStateLabel, type PlanTable } from "./useBookingTablePlan";
const { bookingStatusThemes, tableThemes } = useBookingColors();
const props = defineProps<{
  table: PlanTable;
  area: string;
  day: string;
  live: boolean;
  creationIssue: string;
  sheet?: boolean;
}>();
defineEmits<{ close: []; open: [id: string]; openBill: [id: string]; create: [] }>();
const { t, status } = useBookingText();
const stateLabel = useTableStateLabel();
const sections = computed(() =>
  [
    {
      key: "current",
      label: props.live
        ? t("Current bookings", "ការកក់បច្ចុប្បន្ន")
        : t("Continuing bookings", "ការកក់បន្តពីថ្ងៃមុន"),
      rows: props.table.current,
    },
    {
      key: "upcoming",
      label: t("Upcoming bookings", "ការកក់បន្ទាប់"),
      rows: props.table.upcoming,
    },
  ].filter((g) => g.rows.length),
);
</script>
<template>
  <div class="booking-table-info" :class="{ sheet }" data-no-sheet-drag>
    <header
      class="flex items-start justify-between gap-3 border-b border-outline-gray-1 px-4 py-3"
    >
      <div class="min-w-0">
        <p class="m-0 truncate text-sm text-ink-gray-6">
          {{ area }} · {{ formatBusinessDate(day) }}
        </p>
        <h3
          v-if="!sheet"
          class="m-0 break-words text-lg-semibold text-ink-gray-9"
        >
          {{ table.label }}
        </h3>
      </div>
      <div class="flex shrink-0 items-center gap-1">
        <Badge
          :theme="tableThemes[table.state]"
          :label="stateLabel(table.state)"
        />
        <Button
          type="button"
          variant="ghost"
          :aria-label="t('Close', 'បិទ')"
          @click="$emit('close')"
          ><template #icon><X :size="15" /></template
        ></Button>
      </div>
    </header>
    <div class="min-h-0 overflow-y-auto px-4 py-3">
      <div v-if="live && table.openBills?.length" class="mb-3 grid gap-1.5">
        <Button v-for="bill in table.openBills" :key="bill.id" type="button" variant="outline"
          class="w-full !justify-between"
          :label="table.openBills.length === 1 ? t('View bill','មើលវិក្កយបត្រ') : t('View bill','មើលវិក្កយបត្រ') + ' · ' + saleReferenceLabel(bill)"
          @click="$emit('openBill',bill.id)">
          <template #prefix><ReceiptText :size="15" aria-hidden="true" /></template>
          <template #suffix><ArrowUpRight :size="14" aria-hidden="true" /></template>
        </Button>
      </div>
      <p
        v-else-if="
          table.occupied &&
          !table.current.some((b) => b.status === 'checked_in')
        "
        class="mb-2 text-sm text-ink-blue-6"
      >
        {{ t("Open bill at this table", "តុនេះមានវិក្កយបត្រកំពុងបើក") }}
      </p>
      <p
        v-if="table.overdue || table.overlap"
        class="mb-2 flex flex-wrap gap-1"
      >
        <Badge
          v-if="table.overdue"
          theme="amber"
          :label="t('Overdue checkout', 'ហួសម៉ោងចេញ')"
        />
        <Badge
          v-if="table.overlap"
          theme="amber"
          :label="t('Booking overlap', 'ការកក់ត្រួតគ្នា')"
        />
      </p>
      <div
        v-if="!sections.length"
        class="flex items-center gap-2 py-1 text-sm text-ink-gray-6"
      >
        <CalendarClock :size="16" aria-hidden="true" />{{
          live
            ? t("No bookings assigned to this table.", "មិនមានការកក់សម្រាប់តុនេះទេ។")
            : t("No bookings for this date.", "មិនមានការកក់សម្រាប់ថ្ងៃនេះទេ។")
        }}
      </div>
      <section
        v-for="group in sections"
        :key="group.key"
        :data-bookings="group.key"
        class="mb-3 last:mb-0"
      >
        <h4
          class="mb-2 flex items-center gap-2 text-sm font-medium text-ink-gray-6"
        >
          {{ group.label }}
          <Badge size="sm" :label="String(group.rows.length)" />
        </h4>
        <Button
          v-for="b in group.rows"
          :key="b.id"
          type="button"
          variant="outline"
          class="booking-table-record"
          :aria-label="
            t('Open booking', 'បើកការកក់') +
            ' · ' +
            (b.guestName || b.guestPhone)
          "
          @click="$emit('open', b.id)"
        >
          <span class="record-content">
            <span class="record-time"
              ><Clock3 :size="13" aria-hidden="true" /><strong>{{
                b.arrivalTime
              }}</strong></span
            >
            <span class="grid min-w-0 gap-1">
              <strong
                class="truncate text-base-semibold text-ink-gray-9"
                :title="b.guestName || b.guestPhone"
                >{{ b.guestName || b.guestPhone }}</strong
              >
              <span
                class="flex flex-wrap items-center gap-x-2 text-xs text-ink-gray-6"
              >
                <span>{{ formatBusinessDate(b.arrivalDate) }}</span>
                <span class="inline-flex items-center gap-1"
                  ><Users :size="12" aria-hidden="true" />{{ b.pax }}
                  {{ t("guests", "នាក់") }}</span
                >
              </span>
              <Badge
                class="justify-self-start"
                size="sm"
                :theme="bookingStatusThemes[b.status]"
                :label="status(b.status)"
              />
            </span>
            <ArrowUpRight
              :size="14"
              class="text-ink-gray-5"
              aria-hidden="true"
            />
          </span>
        </Button>
      </section>
    </div>
    <footer class="grid gap-1.5 border-t border-outline-gray-1 p-3">
      <BookingNewButton
        class="w-full"
        size="md"
        :unavailable="creationIssue"
        @create="$emit('create')"
      />
      <p v-if="creationIssue" class="m-0 text-xs text-ink-gray-6">
        {{ creationIssue }}
      </p>
    </footer>
  </div>
</template>
<style scoped>
.booking-table-info {
  display: grid;
  grid-template-rows: auto minmax(0, 1fr) auto;
  width: min(20rem, calc(100vw - 1.5rem));
  max-height: min(27rem, var(--reka-popover-content-available-height, 75dvh));
}
.booking-table-info.sheet {
  width: 100%;
  max-height: min(72dvh, 42rem);
  padding-bottom: env(safe-area-inset-bottom);
}
.booking-table-record {
  height: auto !important;
  width: 100%;
  padding: 0.65rem !important;
  border: 1px solid var(--outline-gray-2) !important;
  border-radius: 0.6rem !important;
  background: var(--surface-base) !important;
  text-align: left;
}
.booking-table-record + .booking-table-record {
  margin-top: 0.4rem;
}
.booking-table-record:hover,
.booking-table-record:focus-visible {
  background: var(--surface-gray-1) !important;
  border-color: var(--outline-gray-3) !important;
}
.record-content {
  display: grid;
  grid-template-columns: auto minmax(0, 1fr) auto;
  align-items: start;
  gap: 0.65rem;
  white-space: normal;
}
.record-time {
  display: grid;
  justify-items: center;
  align-content: center;
  gap: 3px;
  min-width: 3rem;
  padding: 0.4rem;
  border-radius: 0.4rem;
  background: var(--surface-violet-1);
  color: var(--ink-violet-6);
  font-variant-numeric: tabular-nums;
}
[data-bookings="current"] .record-time {
  background: var(--surface-blue-1);
  color: var(--ink-blue-6);
}
.booking-table-record :deep(> span) {
  width: 100%;
  min-width: 0;
}
</style>
