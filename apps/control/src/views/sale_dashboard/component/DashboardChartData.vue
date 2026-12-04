<template>
  <component :is="compact ? BottomSheet : ModalPanel" :open="true" :title="title"
    v-bind="compact ? {} : { size: 'large' as const }"
    @update:open="(value: boolean) => { if (!value) emit('close'); }" @close="emit('close')">
    <div data-no-sheet-drag class="space-y-4 p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))]">
      <div class="max-h-[60dvh] overflow-auto rounded-lg border border-black/10">
        <table class="mobile-record-table w-full min-w-[26rem] text-left text-sm">
          <caption class="sr-only">{{ title }}</caption>
          <thead class="sticky top-0 bg-surface-gray-1 text-ink-gray-6">
            <tr>
              <th scope="col" class="px-4 py-3">{{ t('salesDashboard.businessDate') }}</th>
              <th scope="col" class="px-4 py-3 text-right">{{ t('salesDashboard.currentPeriod') }}</th>
              <th v-if="comparison" scope="col" class="px-4 py-3 text-right">{{ t('salesDashboard.comparisonPeriod') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="row in rows" :key="row.label" class="border-t border-black/5">
              <th scope="row" class="whitespace-nowrap px-4 py-3 font-normal">{{ row.label }}</th>
              <td :data-label="t('salesDashboard.currentPeriod')" class="whitespace-nowrap px-4 py-3 text-right tabular-nums">{{ formatValue(row.current) }}</td>
              <td v-if="comparison" :data-label="t('salesDashboard.comparisonPeriod')" class="whitespace-nowrap px-4 py-3 text-right tabular-nums">{{ formatValue(row.previous) }}</td>
            </tr>
          </tbody>
        </table>
      </div>
      <div class="flex justify-end"><Button variant="subtle" @click="emit('close')">{{ t('common.close') }}</Button></div>
    </div>
  </component>
</template>

<script setup lang="ts">
import { onBeforeUnmount, ref } from 'vue';
import { BottomSheet, Button } from 'frappe-ui';
import { useI18n } from 'vue-i18n';
import ModalPanel from '../../../components/ModalPanel.vue';

defineProps<{
  title: string;
  rows: { label: string; current: number; previous: number }[];
  comparison: boolean;
  formatValue: (value: number) => string;
}>();
const emit = defineEmits<{ close: [] }>();
const { t } = useI18n();
const media = window.matchMedia('(max-width: 767px)');
const compact = ref(media.matches);
const updateLayout = () => { compact.value = media.matches; };
media.addEventListener('change', updateLayout);
onBeforeUnmount(() => media.removeEventListener('change', updateLayout));
</script>
