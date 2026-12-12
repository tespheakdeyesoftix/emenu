<template>
  <ModalPanel
    :open="true"
    :title="employeeLabel"
    size="large"
    mobile-fullscreen
    @close="$emit('close')"
  >
    <div class="mb-3 flex flex-wrap items-center justify-between gap-2">
      <div
        class="flex flex-wrap gap-1.5"
        role="group"
        :aria-label="t('employeeCommission.detail.rates')"
      >
        <Button
          v-for="option in rateOptions"
          :key="option.value"
          :label="option.label"
          :variant="rate === option.value ? 'solid' : 'outline'"
          :theme="rate === option.value ? 'green' : 'gray'"
          :aria-pressed="rate === option.value"
          class="!rounded-full"
          @click="selectRate(option.value)"
        />
      </div>
      <div
        class="flex gap-1 rounded-lg bg-surface-gray-1 p-1"
        role="group"
        :aria-label="t('employeeCommission.detail.layout')"
      >
        <Button
          v-for="option in viewOptions"
          :key="option.value"
          :label="t('employeeCommission.detail.' + option.value)"
          :icon-left="option.icon"
          :variant="view === option.value ? 'outline' : 'ghost'"
          :aria-pressed="view === option.value"
          @click="viewChoice = option.value"
        />
      </div>
    </div>
    <div v-if="view === 'cards'" class="mb-3 flex flex-wrap items-center gap-2">
      <span class="text-xs text-ink-gray-6">{{ t("saleSummary.sortBy") }}</span>
      <Select
        v-model="sortBy"
        :aria-label="t('saleSummary.sortBy')"
        :options="sortOptions"
        size="sm"
        variant="outline"
      />
      <Select
        v-model="sortDirection"
        :aria-label="t('saleSummary.direction')"
        :options="[
          { value: 'asc', label: t('saleSummary.asc') },
          { value: 'desc', label: t('saleSummary.desc') },
        ]"
        size="sm"
        variant="outline"
      />
    </div>
    <div :aria-busy="loading">
      <Alert
        v-if="error"
        theme="red"
        :title="error"
        :primary-action="{ label: t('common.tryAgain'), onClick: load }"
      />
      <LoadingText
        v-else-if="loading && !data?.rows.length"
        :text="t('common.loading')"
        role="status"
      />
      <div
        v-else-if="data?.rows.length"
        ref="list"
        class="max-h-[min(56dvh,31rem)] overflow-auto overscroll-contain rounded-xl"
        :class="{
          'border border-outline-gray-2': view === 'table',
          'opacity-60': loading,
        }"
        role="region"
        :aria-label="employeeLabel"
        tabindex="0"
      >
        <EmployeeCommissionDetailList
          :rows="data.rows"
          :currency="data.currency"
          :timezone="data.timezone"
          :view="view"
          :sort="sort"
          @sort="sortColumn"
        />
      </div>
      <p v-else class="p-4 text-center text-sm text-ink-gray-6">
        {{ t("employeeCommission.empty") }}
      </p>
    </div>
    <template #footer>
      <div
        v-if="data?.total && !error"
        class="flex w-full flex-wrap items-center justify-between gap-2"
      >
        <span class="text-xs text-ink-gray-6" aria-live="polite">
          {{
            t("sales.showing", {
              from: (data.page - 1) * pageSize + 1,
              to: (data.page - 1) * pageSize + data.rows.length,
              total: data.total,
            })
          }}
        </span>
        <div class="ms-auto flex items-center gap-2">
          <Button
            variant="outline"
            icon="lucide-chevron-left"
            :aria-label="t('saleSummary.previous')"
            :disabled="loading || data.page <= 1"
            @click="page = data.page - 1"
          />
          <span class="text-xs text-ink-gray-6">{{
            t("saleSummary.page", { page: data.page, pages: data.pages })
          }}</span>
          <Button
            variant="outline"
            icon="lucide-chevron-right"
            :aria-label="t('saleSummary.next')"
            :disabled="loading || data.page >= data.pages"
            @click="page = data.page + 1"
          />
        </div>
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { computed, ref, watch } from "vue";
import { Alert, Button, LoadingText, Select } from "frappe-ui";
import { useI18n } from "vue-i18n";
import {
  employeeCommissionDetailPageSize as pageSize,
  employeeCommissionDetailColumns,
  type EmployeeCommissionFilters,
} from "../../../../../../../shared/employeeCommissionSummary";
import ModalPanel from "../../../../components/ModalPanel.vue";
import {
  commissionDetailColumnLabel,
  useEmployeeCommissionDetails,
  type CommissionDetailRate,
} from "../composables/useEmployeeCommissionDetails";
import EmployeeCommissionDetailList from "./EmployeeCommissionDetailList.vue";

const props = defineProps<{
  employeeId: string;
  employeeLabel: string;
  filters: EmployeeCommissionFilters;
}>();
defineEmits<{ close: [] }>();
const { t } = useI18n();
const {
  data,
  loading,
  error,
  load,
  view,
  viewChoice,
  rate,
  page,
  selectRate,
  sort,
  sortBy,
  sortDirection,
  sortColumn,
} = useEmployeeCommissionDetails(props.employeeId, props.filters);
const list = ref<HTMLElement>();
watch(
  data,
  () => {
    if (list.value) list.value.scrollTop = 0;
  },
  { flush: "post" },
);
const sortOptions = computed(() =>
  employeeCommissionDetailColumns.map((value) => ({
    value,
    label: t(commissionDetailColumnLabel[value]),
  })),
);
const rateOptions = computed<{ value: CommissionDetailRate; label: string }[]>(
  () => [
    { value: "all", label: t("employeeCommission.detail.all") },
    {
      value: "standard_rate",
      label: t("employeeCommission.metrics.standard_minor"),
    },
    { value: "ot_rate", label: t("employeeCommission.metrics.overtime_minor") },
  ],
);
const viewOptions = [
  { value: "cards", icon: "lucide-layout-grid" },
  { value: "table", icon: "lucide-table-2" },
] as const;
</script>
