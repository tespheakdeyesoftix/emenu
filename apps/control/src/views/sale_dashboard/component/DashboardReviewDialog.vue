<template>
  <ModalPanel :open="true" :title="t('salesDashboard.reviewKinds.' + kind)" size="large" mobile-fullscreen @close="$emit('close')">
    <div class="p-5">
      <LoadingText v-if="loading" role="status" />
      <div v-else-if="error"><Alert theme="red" :title="error" /><Button class="mt-3" @click="load(page)">{{ t('salesDashboard.retry') }}</Button></div>
      <p v-else-if="!rows.length" class="text-center text-sm text-ink-gray-5">{{ t('salesDashboard.noRows') }}</p>
      <div v-else class="divide-y divide-black/10">
        <article v-for="row in rows" :key="row.id" class="py-4 first:pt-0">
          <div class="flex flex-wrap items-start justify-between gap-3">
            <button v-if="row.sale_id" type="button" class="break-all text-left font-mono text-sm font-medium text-teal-800 underline-offset-4 hover:underline" @click="$emit('select', row.sale_id)">{{ row.reference }}</button>
            <span v-else class="break-all font-mono text-sm font-medium">{{ row.reference }}</span>
            <span v-if="row.currency && row.amount_minor !== null" class="text-sm font-semibold tabular-nums">{{ formatPosAmount(row.amount_minor, row.currency) }}</span>
          </div>
          <p class="mb-0 mt-2 text-sm text-ink-gray-5">{{ time(row.at) }} · {{ row.branch_name }} · {{ row.profile_name }}<span v-if="row.actor"> · {{ row.actor }}</span></p>
          <p v-if="row.name" class="mb-0 mt-2 text-sm font-medium">{{ ['cash_in', 'cash_out'].includes(row.name) ? t('salesDashboard.' + row.name) : row.name }}</p>
          <p v-if="row.reason" class="mb-0 mt-2 break-words text-sm">{{ row.reason }}</p>
          <div v-if="row.currency && row.expected_minor !== undefined" class="mt-3 flex flex-wrap gap-4 rounded-lg bg-surface-gray-1 p-3 text-sm">
            <span>{{ t('salesDashboard.expected') }}: {{ formatPosAmount(row.expected_minor, row.currency) }}</span>
            <span>{{ t('salesDashboard.declared') }}: {{ formatPosAmount(row.declared_minor!, row.currency) }}</span>
          </div>
        </article>
      </div>
    </div>
    <template #footer><div class="flex w-full flex-wrap items-center justify-between gap-3"><span class="text-sm text-ink-gray-5">{{ t('salesDashboard.page', { page, total }) }}</span><div class="flex gap-2"><Button :disabled="loading || page === 1" @click="load(page - 1)">{{ t('salesDashboard.previousPage') }}</Button><Button :disabled="loading || !more" @click="load(page + 1)">{{ t('salesDashboard.nextPage') }}</Button></div></div></template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Button, LoadingText } from 'frappe-ui';
import ModalPanel from '../../../components/ModalPanel.vue';
import { formatPosAmount } from '../../../utils/currency';
import { useDashboardReview, type DashboardReviewOptions } from '../composables/useDashboardReview';

const props = defineProps<DashboardReviewOptions>();
defineEmits<{ close: []; select: [id: string] }>();
const { t, rows, error, loading, page, total, more, time, load } = useDashboardReview(props);
</script>
