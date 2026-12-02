<template>
  <section class="card min-w-0 overflow-hidden">
    <div class="flex min-h-16 flex-wrap items-center justify-between gap-2 border-b border-black/5 px-5 py-4">
      <div class="flex items-center gap-2"><h2 class="m-0 text-base font-semibold text-ink-gray-9">{{ title }}</h2><Tooltip v-if="help" :text="help"><button type="button" :aria-label="help" class="text-ink-gray-5"><Info :size="15" /></button></Tooltip></div>
      <slot name="actions" />
    </div>
    <div v-if="rows.length" class="max-h-[32rem] overflow-y-auto p-5">
      <div v-for="row in rows" :key="row.id" class="mb-5 last:mb-0">
        <div class="flex items-start justify-between gap-3 text-sm">
          <button v-if="interactive" type="button" class="min-w-0 text-left font-medium text-ink-gray-9 underline-offset-4 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-teal-600" @click="$emit('select', row)">{{ name(row) }}</button>
          <span v-else class="min-w-0 font-medium text-ink-gray-9">{{ name(row) }}</span>
          <span class="shrink-0 font-semibold tabular-nums" :class="row.net_minor < 0 ? 'text-red-700' : 'text-ink-gray-9'">{{ amount(row.net_minor) }}</span>
        </div>
        <div class="relative mt-2 h-1.5 overflow-hidden rounded-full bg-surface-gray-2" aria-hidden="true">
          <div v-if="hasNegative" class="absolute left-1/2 top-0 h-full w-px bg-gray-400" />
          <div class="absolute h-full rounded-full" :class="row.net_minor < 0 ? 'bg-red-400' : 'bg-teal-600'" :style="bar(row.net_minor)" />
        </div>
        <div class="mt-2 flex flex-wrap items-center justify-between gap-x-3 gap-y-1 text-sm text-ink-gray-5">
          <span v-if="mode === 'products'">{{ t('salesDashboard.quantity') }}: {{ number(row.quantity) }}</span>
          <span v-else-if="mode === 'performance'">{{ number(row.count) }} {{ t('salesDashboard.bills') }}</span>
          <span v-else-if="row.original?.length">{{ row.original.map(value => formatPosAmount(value.amount_minor, value.currency)).join(' · ') }}</span>
          <span v-else>{{ number(row.count) }} {{ t('salesDashboard.bills') }}</span>
          <span v-if="mode === 'performance'">{{ t('salesDashboard.average') }}: {{ row.count ? amount(Math.round((row.billed_minor ?? row.net_minor) / row.count)) : '—' }}</span>
          <span v-else-if="total > 0">{{ (row.net_minor / total * 100).toFixed(1) }}% {{ t('salesDashboard.share') }}</span>
          <span v-if="row.previous_minor !== undefined">{{ t('salesDashboard.previous') }}: {{ amount(row.previous_minor) }}</span>
          <span v-if="mode === 'performance' && row.refund_count">{{ t('salesDashboard.reversalCount', { count: row.refund_count }) }}</span>
        </div>
      </div>
    </div>
    <p v-else class="m-0 px-5 py-12 text-center text-sm text-ink-gray-5">{{ t('salesDashboard.noRows') }}</p>
  </section>
</template>

<script setup lang="ts">
import { computed } from "vue";
import { Tooltip } from "frappe-ui";
import { Info } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import type { DashboardBreakdown, DashboardCurrency } from "../../../../../../shared/posDashboard";
import { formatPosAmount } from "../../../utils/currency";
const props = withDefaults(defineProps<{ title: string; rows: DashboardBreakdown[]; currency: DashboardCurrency; total: number;
  help?: string; mode?: "standard" | "products" | "performance"; interactive?: boolean }>(), { mode: "standard" });
defineEmits<{ select: [row: DashboardBreakdown] }>();
const { t, locale } = useI18n();
const hasNegative = computed(() => props.rows.some(row => row.net_minor < 0));
const maximum = computed(() => Math.max(1, ...props.rows.map(row => Math.abs(row.net_minor))));
const amount = (value: number) => formatPosAmount(value, props.currency);
const number = (value: number) => new Intl.NumberFormat(locale.value, { maximumFractionDigits: 3 }).format(value);
const name = (row: DashboardBreakdown) => row.id === "__adjustment" ? t("salesDashboard.adjustment") : row.name || t("salesDashboard.unknown");
function bar(value: number) {
  const width = Math.abs(value) / maximum.value * (hasNegative.value ? 50 : 100);
  return { width: `${width}%`, left: `${hasNegative.value ? value < 0 ? 50 - width : 50 : 0}%` };
}
</script>
