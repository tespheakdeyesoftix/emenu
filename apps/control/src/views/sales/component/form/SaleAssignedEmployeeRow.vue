<template>
  <div class="rounded-lg border border-outline-gray-2 bg-surface-gray-1 p-3">
    <div
      class="grid grid-cols-[minmax(0,1fr)_auto] items-end gap-3 sm:grid-cols-2 lg:grid-cols-[minmax(0,1.6fr)_minmax(0,2fr)_minmax(0,1fr)_auto]"
    >
      <Combobox
        :model-value="assignment.employeeId || null"
        class="col-span-2 min-w-0 lg:col-span-1"
        :options="options"
        :loading="loading"
        :filterable="false"
        :debounce="750"
        :label="t('employee.name')"
        :placeholder="t('saleForm.chooseEmployee')"
        :empty-text="error || t('saleForm.noEmployees')"
        trigger="button"
        variant="outline"
        size="lg"
        @update:query="search"
        @update:model-value="select"
      />
      <div class="col-span-2 grid min-w-0 grid-cols-2 gap-3 lg:col-span-1">
        <Select
          :model-value="assignment.rateType"
          :label="t('saleForm.commissionType')"
          :options="typeOptions"
          variant="outline"
          size="lg"
          @update:model-value="selectType"
        />
        <Select
          :model-value="selectedDuration || null"
          :label="t('saleForm.commissionDuration')"
          :options="durationOptions"
          :placeholder="t('saleForm.chooseCommissionDuration')"
          variant="outline"
          size="lg"
          @update:model-value="selectDuration"
        />
      </div>
      <TextInput
        v-model="assignment.amount"
        type="number"
        min="0"
        :step="currency === 'USD' ? '0.01' : '1'"
        :label="t('saleForm.commissionAmount') + ' (' + currency + ')'"
        variant="outline"
        size="lg"
      />
      <Button
        type="button"
        icon="lucide-trash-2"
        variant="ghost"
        theme="red"
        size="lg"
        :aria-label="t('saleForm.removeEmployee')"
        @click="$emit('remove')"
      />
    </div>
    <p v-if="!hasConfiguredRates" class="mb-0 mt-2 text-xs text-ink-gray-6">
      {{ t("saleForm.noCommissionDurationRates") }}
    </p>
    <p v-if="error" role="alert" class="mb-0 mt-2 text-sm text-ink-red-4">
      {{ error }}
    </p>
  </div>
</template>
<script setup lang="ts">
import { Button, Select, TextInput } from "frappe-ui";
import Combobox from "../../../../components/DebouncedCombobox.vue";
import type { SaleFormCommission } from "../../saleForm";
import { useSaleEmployeeAssignmentRow } from "../../composables/useSaleEmployeeAssignmentRow";
import { useSaleFormContext } from "../../composables/useSaleForm";
import { useSaleCommissionRate } from "../../composables/useSaleCommissionRate";
const props = defineProps<{ assignment: SaleFormCommission }>();
defineEmits<{ remove: [] }>();
const { t, currency } = useSaleFormContext();
const { options, loading, error, search, select } =
  useSaleEmployeeAssignmentRow(props);
const {
  selectedDuration,
  typeOptions,
  durationOptions,
  selectType,
  selectDuration,
  hasConfiguredRates,
} = useSaleCommissionRate(props);
</script>
