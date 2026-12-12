<template>
  <div v-if="view === 'cards'" class="grid gap-3 sm:grid-cols-2">
    <article
      v-for="row in rows"
      :key="row.id"
      class="min-w-0 rounded-xl border border-outline-gray-2 p-3"
    >
      <div class="flex flex-wrap items-start justify-between gap-2">
        <div class="min-w-0">
          <h3 class="m-0 break-words text-sm font-semibold">
            {{ row.service || "—" }}
          </h3>
          <div class="mt-0.5 text-xs text-ink-gray-6">
            {{ formatBusinessDate(row.date) }}
          </div>
        </div>
        <div class="flex flex-wrap gap-1">
          <Badge
            :label="rateLabel(row.rate)"
            :theme="row.rate === 'ot_rate' ? 'amber' : 'blue'"
          />
          <Badge
            :label="payrollLabel(row.included)"
            :theme="row.included ? 'green' : 'amber'"
          />
        </div>
      </div>
      <dl class="mb-0 mt-3 grid grid-cols-2 gap-3 text-sm">
        <div class="col-span-2">
          <dt class="text-xs text-ink-gray-6">
            {{ t(commissionDetailColumnLabel.createdAt) }}
          </dt>
          <dd class="m-0 font-medium tabular-nums">
            {{ formatCreatedAt(row.createdAt) }}
          </dd>
        </div>
        <div v-for="column in cardFields" :key="column" class="min-w-0">
          <dt class="text-xs text-ink-gray-6">
            {{ t(commissionDetailColumnLabel[column]) }}
          </dt>
          <dd class="m-0 break-words font-medium tabular-nums">
            {{ fieldValue[column](row) }}
          </dd>
        </div>
      </dl>
    </article>
  </div>
  <table v-else class="w-full text-sm">
    <thead class="sticky top-0 z-10 bg-surface-gray-1 text-xs text-ink-gray-7">
      <tr>
        <th
          v-for="column in employeeCommissionDetailColumns"
          :key="column"
          scope="col"
          class="px-2 py-1"
          :class="numericColumns.has(column) ? 'text-end' : 'text-start'"
          :aria-sort="
            sort.by === column
              ? sort.direction === 'asc'
                ? 'ascending'
                : 'descending'
              : undefined
          "
        >
          <Button variant="ghost" size="sm" @click="$emit('sort', column)">
            {{ t(commissionDetailColumnLabel[column]) }}
            <ArrowDown
              v-if="sort.by === column"
              :size="12"
              :class="{ 'rotate-180': sort.direction === 'asc' }"
              aria-hidden="true"
            />
            <ArrowDownUp
              v-else
              :size="12"
              class="text-ink-gray-4"
              aria-hidden="true"
            />
          </Button>
        </th>
      </tr>
    </thead>
    <tbody class="divide-y divide-outline-gray-1">
      <tr v-for="row in rows" :key="row.id">
        <th scope="row" class="min-w-36 p-3 text-start font-medium">
          {{ row.service || "—" }}
          <div
            class="mt-0.5 whitespace-nowrap text-xs font-normal text-ink-gray-6"
          >
            {{ formatBusinessDate(row.date) }}
          </div>
        </th>
        <td class="whitespace-nowrap p-3 tabular-nums">
          {{ formatCreatedAt(row.createdAt) }}
        </td>
        <td class="p-3">
          <Badge
            :label="rateLabel(row.rate)"
            :theme="row.rate === 'ot_rate' ? 'amber' : 'blue'"
          />
        </td>
        <td
          v-for="column in cardFields"
          :key="column"
          class="p-3"
          :class="{
            'whitespace-nowrap text-end tabular-nums':
              numericColumns.has(column),
          }"
        >
          {{ fieldValue[column](row) }}
        </td>
        <td class="whitespace-nowrap p-3">
          <Badge
            :label="payrollLabel(row.included)"
            :theme="row.included ? 'green' : 'amber'"
          />
        </td>
      </tr>
    </tbody>
  </table>
</template>

<script setup lang="ts">
import { computed } from "vue";
import { Badge, Button } from "frappe-ui";
import { ArrowDown, ArrowDownUp } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import {
  employeeCommissionDetailColumns,
  type EmployeeCommissionDetailColumn,
  type EmployeeCommissionDetailRow,
  type EmployeeCommissionDetailSort,
  type EmployeeCommissionRate,
} from "../../../../../../../shared/employeeCommissionSummary";
import type { PayrollCurrency } from "../../../../../../../shared/employeePayroll";
import { formatPosAmount } from "../../../../utils/currency";
import {
  formatBusinessDate,
  parseSaleTimestamp,
} from "../../../../utils/salesTable";
import {
  commissionDetailColumnLabel,
  type CommissionDetailView,
} from "../composables/useEmployeeCommissionDetails";

const props = defineProps<{
  rows: EmployeeCommissionDetailRow[];
  view: CommissionDetailView;
  currency: PayrollCurrency;
  timezone: string;
  sort: EmployeeCommissionDetailSort;
}>();
defineEmits<{ sort: [column: EmployeeCommissionDetailColumn] }>();
const { t } = useI18n();
const rateLabel = (rate: EmployeeCommissionRate) =>
  t(
    rate === "standard_rate"
      ? "employeeCommission.metrics.standard_minor"
      : "employeeCommission.metrics.overtime_minor",
  );
const payrollLabel = (included: boolean) =>
  t(
    included
      ? "employeeCommission.metrics.included_minor"
      : "employeeCommission.metrics.pending_minor",
  );
const cardFields = [
  "portion",
  "minutes",
  "serviceMinor",
  "commissionMinor",
] as const;
const numericColumns = new Set<EmployeeCommissionDetailColumn>([
  "minutes",
  "serviceMinor",
  "commissionMinor",
]);
const fieldValue: Record<
  (typeof cardFields)[number],
  (row: EmployeeCommissionDetailRow) => string
> = {
  portion: (row) => row.portion || "—",
  minutes: (row) =>
    row.minutes === null
      ? "—"
      : t("employeeCommission.detail.minutes", { count: row.minutes }),
  serviceMinor: (row) => formatPosAmount(row.serviceMinor, props.currency),
  commissionMinor: (row) =>
    formatPosAmount(row.commissionMinor, props.currency),
};
const timestampFormat = computed(
  () =>
    new Intl.DateTimeFormat("en-GB", {
      timeZone: props.timezone,
      day: "2-digit",
      month: "2-digit",
      year: "numeric",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
      hourCycle: "h23",
    }),
);
function formatCreatedAt(value: string) {
  const date = parseSaleTimestamp(value);
  return date ? timestampFormat.value.format(date) : "—";
}
</script>
