<script setup lang="ts">
import { useBookingColors, colorHex } from "./useBookingColors";
import { Badge, Button } from "frappe-ui";
import { NumberCard } from "frappe-ui/charts";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../utils/salesTable";
import { useBookingText } from "./bookingLabels";
import { useBookingOverview } from "./useBookingOverview";
import type { Workspace } from "./useBookings";

const { bookingStatusThemes } = useBookingColors();
const { w } = defineProps<{ w: Workspace }>();
const { t, status } = useBookingText();
const { metrics, drill, monthCards, lists } = useBookingOverview(w);
</script>
<template>
  <section class="grid min-w-0 gap-3">
    <h2 class="m-0 text-lg-semibold">
      {{ t("Today", "ថ្ងៃនេះ") }}
      <span class="ml-1 text-sm font-normal text-ink-gray-6">{{
        formatBusinessDate(w.today.value)
      }}</span>
    </h2>
    <div class="grid grid-cols-2 gap-3 md:grid-cols-3 xl:grid-cols-6">
      <NumberCard
        v-for="(metric, index) in metrics"
        :key="metric.name"
        :title="metric.name"
        :value="w.busy.value && !w.overview.value ? null : metric.value"
         :color="metric.filters.status === 'requested' ? colorHex[bookingStatusThemes.requested] : metric.filters.status === 'checked_in' && metric.filters.metric === 'active' ? colorHex[bookingStatusThemes.checked_in] : 'var(--chart-categorical-' + [1, 3, 1, 7, 5, 9][index] + ')'"
      >
        <template #actions
          ><Button
            variant="ghost"
            size="sm"
            icon="lucide-arrow-up-right"
            :aria-label="metric.name"
            @click="drill(metric)"
        /></template>
      </NumberCard>
    </div>
  </section>
  <section class="grid min-w-0 gap-3">
    <h2 class="m-0 text-lg-semibold">
      {{ t("Month to date", "ចាប់ពីដើមខែមកទល់ថ្ងៃនេះ") }}
      <span class="ml-1 text-sm font-normal text-ink-gray-6"
        >{{ formatBusinessDate(w.today.value.slice(0, 7) + "-01") }} –
        {{ formatBusinessDate(w.today.value) }}</span
      >
    </h2>
    <div class="grid grid-cols-2 gap-3 lg:grid-cols-4">
      <NumberCard
        v-for="metric in monthCards"
        :key="metric.label"
        :title="metric.label"
        :value="metric.value ?? null"
        :color="metric.color"
      />
    </div>
  </section>
  <div class="grid min-w-0 gap-4 xl:grid-cols-3">
    <section
      v-for="list in lists"
      :key="list.key"
      class="min-w-0 rounded-6 border border-outline-gray-2 p-4"
    >
      <header class="mb-3 flex items-center justify-between gap-2">
        <h2 class="m-0 text-lg-semibold">{{ list.label }}</h2>
        <Button
          v-if="list.key === 'today'"
          variant="ghost"
          :label="t('View all', 'មើលទាំងអស់')"
          @click="drill(metrics[0])"
        />
      </header>
      <p v-if="!list.rows.length" class="text-sm text-ink-gray-6">
        {{
          w.busy.value
            ? t("Loading…", "កំពុងផ្ទុក…")
            : t("No bookings", "មិនមានការកក់")
        }}
      </p>
      <ul v-else class="m-0 list-none divide-y divide-outline-gray-1 p-0">
        <li v-for="b in list.rows" :key="b.id">
          <RouterLink
            :to="w.bookingRoute(b.id)"
            class="grid gap-1 rounded p-2 hover:bg-surface-gray-2 focus-visible:ring-2"
          >
            <div class="flex min-w-0 items-center justify-between gap-2">
              <strong class="truncate">{{ (b.guestName || b.guestPhone) }}</strong
              ><Badge
                :theme="bookingStatusThemes[b.status]"
                :label="status(b.status)"
              />
            </div>
            <span class="text-sm text-ink-gray-7"
              >{{ formatBusinessDate(b.arrivalDate) }} · {{ b.arrivalTime }} ·
              {{ b.pax }} {{ t("guests", "នាក់") }}</span
            >
            <span v-if="list.key === 'recent'" class="text-xs text-ink-gray-6"
              >{{ t("Added", "បានបន្ថែម") }}
              {{ formatSaleTimestamp(b.createdAt, w.timezone.value) }}</span
            >
            <span
              v-if="w.branches.value.length > 1"
              class="text-xs text-ink-gray-6"
              >{{ b.branchName }}</span
            >
          </RouterLink>
        </li>
      </ul>
    </section>
  </div>
</template>
