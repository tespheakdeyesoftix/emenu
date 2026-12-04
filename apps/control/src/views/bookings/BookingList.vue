<script setup lang="ts">
import { useBookingColors } from "./useBookingColors";
import { formatBusinessDate } from "../../utils/salesTable";
import { computed } from "vue";
import { Alert, Badge, Button, LoadingText } from "frappe-ui";
import ResponsiveListView from "../../components/ResponsiveListView.vue";
import { CalendarDays } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import type {
  HostBooking,
  HostStatus,
} from "../../../../../shared/bookingHost";
import type { Workspace } from "./useBookings";
import { useBookingText } from "./bookingLabels";
import BookingListFilters from "./BookingListFilters.vue";
const { bookingStatusThemes } = useBookingColors();
const { w } = defineProps<{ w: Workspace }>();
const { t } = useI18n();
const { t: label, status } = useBookingText();
const columns = computed(() =>
  [
    { key: "id", label: label("Reference", "លេខកក់"), width: "178px" },
    {
      key: "guestName",
      label: label("Guest", "ភ្ញៀវ"),
      width: "minmax(145px,1fr)",
    },
    { key: "arrivalAt", label: label("Arrival", "ពេលមកដល់"), width: "148px" },
    {
      key: "branchName",
      label: label("Branch", "សាខា"),
      width: "minmax(136px,1fr)",
    },
    {
      key: "pax",
      label: label("Pax", "ចំនួនភ្ញៀវ"),
      width: "58px",
      align: "end" as const,
    },
    { key: "status", label: label("Status", "ស្ថានភាព"), width: "112px" },
  ].filter(
    (column) => column.key !== "branchName" || w.branches.value.length > 1,
  ),
);

const options = {
  selectable: false,
  rowHeight: 64,
  getRowRoute: (row: HostBooking) => w.bookingRoute(row.id),
};
const first = computed(() => (w.serverPage.value - 1) * 100 + 1);
const filtered = computed(() => Object.values(w.filters).some(Boolean));
</script>
<template>
  <BookingListFilters :w="w" />
  <section class="card mt-5 overflow-hidden" :aria-busy="w.busy.value">
    <LoadingText
      v-if="w.busy.value"
      :text="t('common.loading')"
      role="status"
      class="sr-only"
    />
    <div v-if="w.error.value" class="p-5">
      <Alert theme="red" :title="w.error.value" /><Button
        variant="subtle"
        class="mt-3"
        @click="w.version.value++"
        >{{ t("common.tryAgain") }}</Button
      >
    </div>
    <div
      v-else-if="w.busy.value && !w.records.value.length"
      aria-hidden="true"
      class="space-y-4 p-5"
    >
      <div
        v-for="i in 6"
        :key="i"
        class="h-12 animate-pulse rounded-lg bg-surface-gray-2"
      />
    </div>
    <div
      v-else-if="!w.records.value.length"
      class="flex flex-col items-center px-6 py-16 text-center"
    >
      <div class="mb-4 rounded-2xl bg-surface-gray-2 p-4 text-ink-gray-5">
        <CalendarDays :size="26" />
      </div>
      <h3 class="m-0 text-lg font-semibold text-ink-gray-9">
        {{
          filtered
            ? label("No matching bookings", "រកមិនឃើញការកក់")
            : label("No bookings yet", "មិនទាន់មានការកក់")
        }}
      </h3>
      <p v-if="filtered" class="mb-0 mt-2 text-sm text-ink-gray-5">
        {{ t("sales.adjustFilters") }}
      </p>
    </div>
    <template v-else>
      <div
        v-if="w.records.value.some((b) => b.tableConflict)"
        class="px-5 pt-4"
      >
        <Alert
          theme="amber"
          :title="
            label(
              'Review the flagged table assignments in the booking details.',
              'សូមពិនិត្យតុដែលកក់ត្រួតគ្នាក្នុងព័ត៌មានការកក់។',
            )
          "
        />
      </div>
      <div class="overflow-x-auto" :class="{ 'opacity-60': w.busy.value }">
        <ResponsiveListView
          card-action
          :columns="columns"
          :rows="w.records.value"
          row-key="id"
          :options="options"
          class="!w-full p-2"
          :class="
            w.branches.value.length > 1 ? 'min-w-[885px]' : 'min-w-[735px]'
          "
        >
          <template #cell="{ column, row, item }">
            <span
              v-if="column.key === 'id'"
              class="block truncate font-mono text-sm font-medium"
              :title="row.id"
              >{{ row.id }}</span
            >
            <div v-else-if="column.key === 'guestName'" class="min-w-0">
              <p class="m-0 truncate text-base-medium">{{ (row.guestName || row.guestPhone) }}</p>
              <p
                v-if="row.guestPhone && row.guestName"
                class="m-0 mt-1 truncate text-sm text-ink-gray-5"
              >
                {{ row.guestPhone }}
              </p>
            </div>
            <div v-else-if="column.key === 'arrivalAt'" class="min-w-0">
              <p class="m-0 text-base">
                {{ formatBusinessDate(row.arrivalDate) }}
              </p>
              <p class="m-0 mt-1 text-sm text-ink-gray-5">
                {{ row.arrivalTime }}
              </p>
            </div>
            <div
              v-else-if="column.key === 'status'"
              class="flex flex-wrap gap-1"
            >
              <Badge
                :theme="bookingStatusThemes[row.status as HostStatus]"
                :label="status(row.status)"
              /><Badge
                v-if="row.tableConflict"
                theme="amber"
                :label="label('Table conflict', 'តុត្រួតគ្នា')"
              />
            </div>
            <span
              v-else
              class="block truncate text-base"
              :class="{ 'text-right tabular-nums': column.key === 'pax' }"
              :title="String(item ?? '')"
              >{{ item }}</span
            >
          </template></ResponsiveListView
        >
      </div>
      <div
        class="flex flex-wrap items-center justify-between gap-3 border-t border-outline-gray-1 px-5 py-4"
      >
        <span class="text-sm text-ink-gray-5" aria-live="polite">{{
          t("sales.showing", {
            from: first,
            to: first + w.records.value.length - 1,
            total: w.total.value,
          })
        }}</span>
        <div class="flex items-center gap-2">
          <Button
            variant="subtle"
            :disabled="w.busy.value || w.serverPage.value <= 1"
            @click="w.serverPage.value--"
            >{{ t("pages.orders.previous") }}</Button><span
            class="px-2 text-sm text-ink-gray-6"
            >{{ t("pages.orders.page", { page: w.serverPage.value }) }}</span
          ><Button
            variant="subtle"
            :disabled="w.busy.value || !w.hasMore.value"
            @click="w.serverPage.value++"
            >{{ t("pages.orders.next") }}</Button
          >
        </div>
      </div>
    </template>
  </section>
</template>
