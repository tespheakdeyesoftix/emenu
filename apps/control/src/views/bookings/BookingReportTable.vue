<script setup lang="ts">
import { Badge, Button, Select } from "frappe-ui";
import { ArrowDown, ArrowDownUp, CalendarDays } from "lucide-vue-next";
import { formatBusinessDate } from "../../utils/salesTable";
import { useBookingColors } from "./useBookingColors";
import type { BookingReportState } from "./useBookingReports";
defineProps<{ r: BookingReportState; busy: boolean; expanded?: boolean }>();
defineEmits<{ expand: [] }>();
const { bookingStatusThemes } = useBookingColors();
</script>
<template>
  <section
    class="overflow-hidden rounded-2xl border border-slate-200 bg-white"
    :aria-label="r.title.value"
    :aria-busy="busy"
  >
    <div
      v-if="!expanded"
      class="flex items-start justify-between gap-4 p-5 sm:p-6"
    >
      <div>
        <div class="flex items-center gap-2">
          <h2 class="text-base font-semibold text-slate-900">
            {{ r.title.value }}
          </h2>
          <Badge :label="r.rows.value.length" />
        </div>
      </div>
      <Button
        variant="ghost"
        icon="lucide-expand"
        :aria-label="r.t('Expand report', 'ពង្រីករបាយការណ៍')"
        aria-haspopup="dialog"
        @click="$emit('expand')"
      />
    </div>
    <div
      class="flex flex-wrap items-center gap-3 border-y border-slate-100 bg-slate-50/70 px-5 py-3"
    >
      <div class="ml-auto flex flex-wrap items-center gap-2">
        <Select
          v-model="r.sortBy.value"
          size="sm"
          variant="outline"
          :aria-label="r.t('Sort by', 'តម្រៀបតាម')"
          :options="
            r.columns.value.map((c) => ({ value: c.key, label: c.label }))
          "
        />
        <Select
          v-model="r.sortDir.value"
          size="sm"
          variant="outline"
          :aria-label="r.t('Sort direction', 'ទិសតម្រៀប')"
          :options="[
            { value: 'asc', label: r.t('Ascending', 'តូចទៅធំ') },
            { value: 'desc', label: r.t('Descending', 'ធំទៅតូច') },
          ]"
        />
      </div>
    </div>
    <div
      class="overflow-auto"
      :class="expanded ? 'max-h-[calc(100dvh-19rem)]' : 'max-h-[520px]'"
      tabindex="0"
      :aria-label="r.title.value"
    >
      <table class="report-table mobile-record-table">
        <caption class="sr-only">
          {{
            r.title.value
          }}
          —
          {{
            r.dateScope.value
          }}
        </caption>
        <thead>
          <tr>
            <th
              v-for="column in r.columns.value"
              :key="column.key"
              :class="{ numeric: column.numeric }"
              :aria-sort="
                r.sortBy.value === column.key
                  ? r.sortDir.value === 'asc'
                    ? 'ascending'
                    : 'descending'
                  : 'none'
              "
            >
              <Button
                variant="ghost"
                size="sm"
                :disabled="busy"
                @click="r.sort(column.key)"
              >
                {{ column.label }}
                <ArrowDown
                  v-if="r.sortBy.value === column.key"
                  :size="12"
                  :class="{ 'rotate-180': r.sortDir.value === 'asc' }"
                  aria-hidden="true"
                />
                <ArrowDownUp
                  v-else
                  :size="12"
                  class="text-slate-300"
                  aria-hidden="true"
                />
              </Button>
            </th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="row in r.pagedRows.value" :key="row.id">
            <td
              v-for="column in r.columns.value"
              :key="column.key"
              :data-label="column.label"
              :class="{ numeric: column.numeric }"
            >
              <RouterLink
                v-if="column.key === 'id'"
                :to="r.bookingRoute(row.id)"
                class="whitespace-nowrap font-medium text-ink-blue-5 hover:underline"
                >{{ row.id }}</RouterLink
              >
              <Badge
                v-else-if="column.key === 'status'"
                :theme="bookingStatusThemes[row.status]"
                :label="r.status(row.status)"
              />
              <div
                v-else-if="column.key === 'arrivalDate'"
                class="whitespace-nowrap"
              >
                <span>{{ formatBusinessDate(row.arrivalDate) }}</span>
                <span class="ml-2 text-ink-gray-5">{{ row.arrivalTime }}</span>
              </div>
              <div v-else-if="column.key === 'guestName'" class="grid gap-0.5">
                <span v-if="row.guestName || !row.guestPhone">{{
                  r.cell(row, column.key)
                }}</span>
                <span
                  v-if="row.guestPhone"
                  class="whitespace-nowrap text-xs text-ink-gray-6"
                  >{{ row.guestPhone }}</span
                >
              </div>
              <div
                v-else-if="column.key === 'pax'"
                class="grid gap-0.5 whitespace-nowrap"
              >
                <span class="font-semibold text-teal-700">{{
                  r.number(row.pax)
                }}</span>
                <span class="text-xs text-ink-gray-6">{{
                  r.partyBreakdown(row.adults, row.children)
                }}</span>
              </div>
              <span v-else>{{ r.cell(row, column.key) }}</span>
            </td>
          </tr>
          <tr v-if="!r.rows.value.length">
            <td :colspan="r.columns.value.length" class="!py-14 text-center">
              <CalendarDays
                :size="30"
                class="mx-auto mb-3 text-slate-300"
                aria-hidden="true"
              />
              <p class="font-semibold text-slate-700">
                {{
                  r.t(
                    "No bookings in this period.",
                    "គ្មានការកក់នៅក្នុងរយៈពេលនេះទេ។",
                  )
                }}
              </p>
            </td>
          </tr>
        </tbody>
        <tfoot v-if="r.rows.value.length">
          <tr>
            <td
              v-for="column in r.columns.value"
              :key="column.key"
              :class="{ numeric: column.numeric }"
            >
              <span v-if="column.key === 'id'">{{ r.t("Total", "សរុប") }}</span>
              <div
                v-else-if="column.key === 'pax'"
                class="grid gap-0.5 whitespace-nowrap"
              >
                <span>{{ r.number(r.totals.value.guests) }}</span>
                <span class="text-xs font-normal text-ink-gray-6">
                  {{
                    r.partyBreakdown(
                      r.totals.value.adults,
                      r.totals.value.children,
                    )
                  }}
                </span>
              </div>
            </td>
          </tr>
        </tfoot>
      </table>
    </div>
    <div
      class="flex flex-wrap items-center justify-between gap-3 border-t border-slate-200 px-5 py-4 text-xs text-slate-500"
    >
      <div class="flex items-center gap-2">
        <span>{{ r.t("Rows per page", "ជួរដេកក្នុងមួយទំព័រ") }}</span>
        <Select
          v-model="r.pageSize.value"
          size="sm"
          variant="outline"
          :aria-label="r.t('Rows per page', 'ជួរដេកក្នុងមួយទំព័រ')"
          :options="
            [10, 25, 50, 100].map((value) => ({ value, label: String(value) }))
          "
        />
      </div>
      <div class="flex items-center gap-3">
        <span
          >{{ r.t("Page", "ទំព័រ") }} {{ r.page.value }} /
          {{ r.pages.value }}</span
        >
        <Button
          variant="outline"
          icon="lucide-chevron-left"
          :aria-label="r.t('Previous page', 'ទំព័រមុន')"
          :disabled="busy || r.page.value <= 1"
          @click="r.page.value--"
        />
        <Button
          variant="outline"
          icon="lucide-chevron-right"
          :aria-label="r.t('Next page', 'ទំព័របន្ទាប់')"
          :disabled="busy || r.page.value >= r.pages.value"
          @click="r.page.value++"
        />
      </div>
    </div>
  </section>
</template>
<style scoped>
.report-table {
  width: 100%;
  min-width: 42rem;
  border-collapse: separate;
  border-spacing: 0;
  font-size: 13px;
}
.report-table th {
  position: sticky;
  top: 0;
  z-index: 1;
  background: #f8fafc;
  padding: 14px 20px;
  border-bottom: 1px solid #e2e8f0;
  color: #64748b;
  text-align: left;
  font-size: 11px;
  font-weight: 600;
}
.report-table td {
  padding: 17px 20px;
  border-bottom: 1px solid #f1f5f9;
  color: #475569;
}
.report-table .numeric {
  text-align: right;
  font-variant-numeric: tabular-nums;
}
.report-table tbody tr:hover td {
  background-color: #f8fafc;
}
.report-table tfoot td {
  position: sticky;
  bottom: 0;
  background: #f8fafc;
  border-top: 1px solid #e2e8f0;
  font-weight: 600;
}
@media (max-width: 639px) {
  .report-table th,
  .report-table td {
    padding: 14px 12px;
  }
}
</style>
