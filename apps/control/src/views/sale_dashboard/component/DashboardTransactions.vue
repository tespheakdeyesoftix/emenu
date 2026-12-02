<template>
  <div v-if="rows.length" class="overflow-x-auto">
    <table class="hidden w-full border-collapse text-left text-sm lg:table">
      <thead class="bg-surface-gray-1 text-ink-gray-5"><tr>
        <th v-for="key in ['time', 'receipt', 'register', 'customerTable', 'saleType', 'status', 'payments', 'amount']" :key="key" class="whitespace-nowrap px-4 py-3 font-medium" :class="{ 'text-right': key === 'amount' }">{{ t('salesDashboard.' + key) }}</th>
      </tr></thead>
      <tbody><tr v-for="row in rows" :key="row.id" class="border-t border-black/5 hover:bg-surface-gray-1">
        <td class="whitespace-nowrap px-4 py-4 text-ink-gray-5">{{ time(row.status === 'paid' ? row.settled_at || row.created_at : row.created_at) }}</td>
        <td class="px-4 py-4"><button type="button" class="font-mono font-medium text-teal-800 underline-offset-4 hover:underline" :title="fullSaleReference(row)" @click="$emit('select', row.id)">{{ saleReferenceLabel(row) }}</button></td>
        <td class="px-4 py-4"><p class="m-0 whitespace-nowrap font-medium">{{ row.profile_name }}</p><p class="m-0 mt-1 text-ink-gray-5">{{ row.branch_name }}</p></td>
        <td class="px-4 py-4"><p class="m-0">{{ row.customer_name }}</p><p v-if="row.table_label" class="m-0 mt-1 text-ink-gray-5">{{ row.table_label }}</p></td>
        <td class="px-4 py-4">{{ row.sale_type_name }}</td>
        <td class="px-4 py-4"><Badge :theme="theme(row)" :label="t('selling.statuses.' + status(row))" /></td>
        <td class="px-4 py-4 text-ink-gray-5">{{ row.payment_methods.join(' · ') || '—' }}</td>
        <td class="whitespace-nowrap px-4 py-4 text-right tabular-nums"><p class="m-0 font-semibold">{{ amount(row.reporting_minor) }}</p><p v-if="row.currency !== currency" class="m-0 mt-1 text-ink-gray-5">{{ formatPosAmount(row.total_minor, row.currency) }}</p></td>
      </tr></tbody>
    </table>
    <div class="divide-y divide-black/5 lg:hidden">
      <button v-for="row in rows" :key="row.id" type="button" class="block w-full p-4 text-left hover:bg-surface-gray-1" @click="$emit('select', row.id)">
        <div class="flex items-center justify-between gap-3"><span class="font-mono text-sm font-medium text-teal-800">{{ saleReferenceLabel(row) }}</span><Badge :theme="theme(row)" :label="t('selling.statuses.' + status(row))" /></div>
        <div class="mt-3 flex items-start justify-between gap-3"><span class="text-sm">{{ row.customer_name }}<span v-if="row.table_label"> · {{ row.table_label }}</span></span><span class="shrink-0 text-base font-semibold">{{ amount(row.reporting_minor) }}</span></div>
        <div class="mt-2 text-sm text-ink-gray-5">{{ row.branch_name }} · {{ row.profile_name }} · {{ row.sale_type_name }}</div>
        <div class="mt-2 flex flex-wrap justify-between gap-2 text-sm text-ink-gray-5"><span>{{ time(row.status === 'paid' ? row.settled_at || row.created_at : row.created_at) }}</span><span>{{ row.payment_methods.join(' · ') }}</span></div>
        <p v-if="row.currency !== currency" class="mb-0 mt-1 text-right text-sm text-ink-gray-5">{{ formatPosAmount(row.total_minor, row.currency) }}</p>
      </button>
    </div>
  </div>
  <p v-else class="m-0 px-5 py-12 text-center text-sm text-ink-gray-5">{{ t('salesDashboard.noRows') }}</p>
</template>

<script setup lang="ts">
import { Badge } from "frappe-ui";
import { useI18n } from "vue-i18n";
import type { DashboardCurrency, DashboardSale } from "../../../../../../shared/posDashboard";
import { formatPosAmount } from "../../../utils/currency";
import { fullSaleReference, saleReferenceLabel } from "../../../utils/saleReference";
const props = defineProps<{ rows: DashboardSale[]; currency: DashboardCurrency; timezone: string }>();
defineEmits<{ select: [id: string] }>();
const { t, locale } = useI18n();
const amount = (value: number | null) => value === null ? '—' : formatPosAmount(value, props.currency);
const time = (value: string) => new Intl.DateTimeFormat(locale.value, { timeZone: props.timezone, month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' }).format(new Date(value));
const status = (row: DashboardSale) => row.reverses_sale_id ? 'reversal' : row.reversed_by_sale_id ? 'reversed' : row.status;
function theme(row: DashboardSale): "green" | "red" | "amber" | "blue" | "gray" {
  const value = status(row);
  return value === 'paid' ? 'green' : ['cancelled', 'reversed'].includes(value) ? 'red' : ['reversal', 'bill_requested'].includes(value) ? 'amber' : value === 'submitted' ? 'blue' : 'gray';
}
</script>
