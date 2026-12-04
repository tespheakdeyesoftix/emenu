<template>
  <ModalPanel :open="true" :title="t('salesDashboard.details')" size="large" mobile-fullscreen @close="$emit('close')">
    <div class="p-5">
      <LoadingText v-if="loading" role="status" />
      <div v-else-if="error"><Alert theme="red" :title="error" /><Button class="mt-3" @click="load">{{ t('salesDashboard.retry') }}</Button></div>
      <template v-else-if="detail">
        <div class="flex flex-wrap items-start justify-between gap-4">
          <div><h3 class="m-0 break-all font-mono text-lg font-semibold">{{ detail.sale.document_number || detail.sale.id }}</h3><p class="mb-0 mt-2 text-sm text-ink-gray-5">{{ detail.sale.branch_name }} · {{ detail.sale.profile_name }}</p></div>
          <Badge :label="t('selling.statuses.' + (detail.sale.reverses_sale_id ? 'reversal' : detail.sale.reversed_by_sale_id ? 'reversed' : detail.sale.status))" />
        </div>
        <dl class="my-5 grid grid-cols-1 gap-4 rounded-xl bg-surface-gray-1 p-4 text-sm sm:grid-cols-2">
          <div><dt class="text-ink-gray-5">{{ t('salesDashboard.customerTable') }}</dt><dd class="m-0 mt-1 font-medium">{{ detail.sale.customer_name }} {{ detail.sale.table_label ? ' · ' + detail.sale.table_label : '' }}</dd></div>
          <div><dt class="text-ink-gray-5">{{ t('salesDashboard.businessDate') }}</dt><dd class="m-0 mt-1">{{ formatBusinessDate(detail.sale.business_date) }} · {{ time(detail.sale.settled_at || detail.sale.created_at) }}</dd></div>
          <div><dt class="text-ink-gray-5">{{ t('salesDashboard.saleType') }}</dt><dd class="m-0 mt-1">{{ detail.sale.sale_type_name }}</dd></div>
          <div><dt class="text-ink-gray-5">{{ t('salesDashboard.settledBy') }}</dt><dd class="m-0 mt-1">{{ detail.sale.settled_by_name || '—' }}</dd></div>
          <div><dt class="text-ink-gray-5">{{ t('salesDashboard.guests') }}</dt><dd class="m-0 mt-1">{{ detail.sale.guest_cover ?? '—' }}</dd></div>
          <div><dt class="text-ink-gray-5">{{ t('salesDashboard.exchangeRate') }}</dt><dd class="m-0 mt-1">{{ exchangeRateLabel(detail.sale.secondary_exchange_rate, detail.sale.currency) || '—' }}</dd></div>
        </dl>
        <div v-for="[label, linked] in [[t('salesDashboard.reverses'), detail.sale.reverses_sale_id], [t('salesDashboard.reversedBy'), detail.sale.reversed_by_sale_id]]" :key="label!" class="text-sm">
          <p v-if="linked">{{ label }}: <button class="break-all text-teal-800 underline" @click="$emit('select', linked)">{{ linked }}</button></p>
        </div>
        <h4 class="mb-3 text-base font-semibold">{{ t('salesDashboard.items') }}</h4>
        <div class="overflow-x-auto"><table class="mobile-record-table w-full text-left text-sm"><thead class="text-ink-gray-5"><tr><th class="py-2">{{ t('salesDashboard.product') }}</th><th class="px-3 py-2 text-right">{{ t('salesDashboard.quantity') }}</th><th class="py-2 text-right">{{ t('salesDashboard.amount') }}</th></tr></thead>
          <tbody><tr v-for="line in detail.lines" :key="line.id" class="border-t border-black/5" :class="{ 'text-ink-gray-5': line.status === 'void' }"><td :data-label="t('salesDashboard.product')" class="py-3"><span :class="{ 'line-through': line.status === 'void' }">{{ line.product_name }} {{ line.portion_name ? ' · ' + line.portion_name : '' }}</span><p v-if="line.status === 'void'" class="m-0 mt-1 text-sm text-red-700">{{ t('salesDashboard.void') }} · {{ line.void_reason }}</p><p v-else-if="line.discount_minor" class="m-0 mt-1 text-ink-gray-5">{{ t('salesDashboard.discounts') }}: {{ original(line.discount_minor) }}</p></td><td :data-label="t('salesDashboard.quantity')" class="px-3 py-3 text-right tabular-nums">{{ line.quantity }}</td><td :data-label="t('salesDashboard.amount')" class="whitespace-nowrap py-3 text-right tabular-nums">{{ original(line.total_minor) }}</td></tr></tbody>
        </table></div>
        <dl class="ml-auto mt-4 max-w-sm space-y-2 border-t border-black/10 pt-4 text-sm">
          <div v-for="item in totals" :key="item.label" class="flex justify-between gap-3"><dt>{{ item.label }}</dt><dd class="m-0 tabular-nums">{{ original(item.value) }}</dd></div>
          <div class="flex justify-between gap-3 border-t border-black/10 pt-3 text-base font-semibold"><dt>{{ t('salesDashboard.total') }}</dt><dd class="m-0">{{ original(detail.sale.total_minor) }}</dd></div>
          <div class="flex justify-between gap-3"><dt>{{ t('salesDashboard.tips') }}</dt><dd class="m-0">{{ original(detail.sale.tip_minor) }}</dd></div>
          <div v-if="detail.sale.currency_rounding_minor" class="flex justify-between gap-3"><dt>{{ t('salesDashboard.currencyRounding') }}</dt><dd class="m-0">{{ original(detail.sale.currency_rounding_minor) }}</dd></div>
          <div class="flex justify-between gap-3 font-semibold"><dt>{{ t('salesDashboard.payable') }}</dt><dd class="m-0">{{ original(detail.sale.total_minor + detail.sale.tip_minor + (detail.sale.currency_rounding_minor ?? 0)) }}</dd></div>
          <div v-if="detail.sale.currency !== currency" class="flex justify-between gap-3 text-ink-gray-5"><dt>{{ t('salesDashboard.currency', { currency }) }}</dt><dd class="m-0">{{ detail.sale.reporting_payable_minor === null ? '—' : formatPosAmount(detail.sale.reporting_payable_minor, currency) }}</dd></div>
        </dl>
        <h4 class="mt-6 text-base font-semibold">{{ t('salesDashboard.activePayments') }}</h4>
        <div v-for="payment in detail.payments" :key="payment.id" class="flex justify-between gap-4 border-t border-black/5 py-3 text-sm"><span>{{ payment.payment_type_name }}<span v-if="payment.reference" class="ml-2 text-ink-gray-5">{{ payment.reference }}</span></span><span class="whitespace-nowrap font-medium tabular-nums">{{ formatPosAmount(payment.amount_minor, payment.currency) }}</span></div>
        <p v-if="!detail.payments.length" class="text-sm text-ink-gray-5">{{ t('salesDashboard.noRows') }}</p>
        <p v-if="detail.sale.note" class="break-words text-sm"><strong>{{ t('salesDashboard.notes') }}:</strong> {{ detail.sale.note }}</p>
        <p v-if="detail.sale.reason" class="break-words text-sm"><strong>{{ t('salesDashboard.reason') }}:</strong> {{ detail.sale.reason }}</p>
        <template v-if="detail.reopens.length"><h4 class="mt-6 text-base font-semibold">{{ t('salesDashboard.reopenHistory') }}</h4><div v-for="event in detail.reopens" :key="event.reopened_at" class="border-t border-black/5 py-3 text-sm"><p class="m-0 text-ink-gray-5">{{ time(event.reopened_at) }} · {{ event.reopened_by_name }}</p><p class="mb-0 mt-1">{{ event.reason }}</p></div></template>
      </template>
    </div>
    <template #footer><Button @click="$emit('close')">{{ t('salesDashboard.close') }}</Button></template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Badge, Button, LoadingText } from 'frappe-ui';
import ModalPanel from '../../../components/ModalPanel.vue';
import { exchangeRateLabel } from '../../../../exchangeRate';
import { formatBusinessDate } from '../../../utils/salesTable';
import { formatPosAmount } from '../../../utils/currency';
import { useDashboardSale, type DashboardSaleOptions } from '../composables/useDashboardSale';

const props = defineProps<DashboardSaleOptions>();
defineEmits<{ close: []; select: [id: string] }>();
const { t, detail, error, loading, original, time, totals, load } = useDashboardSale(props);
</script>
