<template>
  <div
    v-for="field in fields"
    :key="field"
    class="min-w-0"
    :class="inModal ? 'w-full' : 'shrink-0'"
    :style="inModal ? undefined : { width: salesFilterWidths[field] + 'px' }"
  >
    <DateRangePicker
      v-if="field === 'dateRange'"
      :model-value="model.dateRange"
      :open-on-focus="false"
      size="lg"
      variant="outline"
      format="DD/MM/YYYY"
      align="start"
      :typeable="!inSheet"
      class="w-full min-w-0"
      :label="inModal ? t(labels[field]) : undefined"
      :aria-label="t(labels[field])"
      :placeholder="t('sales.dateRange')"
      @update:model-value="updateDateRange"
    >
      <template #prefix
        ><CalendarDays :size="16" aria-hidden="true"
      /></template>
      <template #actions="{ fromDate, clear }">
        <Button
          variant="ghost"
          :label="t('common.clear')"
          :disabled="!fromDate"
          @click="clear"
        />
      </template>
    </DateRangePicker>
    <Combobox
      v-else-if="
        field === 'customerId' ||
        field === 'tableId' ||
        field === 'paymentTypeId'
      "
      size="lg"
      variant="outline"
      trigger="button"
      class="w-full min-w-0"
      :model-value="textValue(field) || null"
      :options="choices[field]"
      :label="inModal ? t(labels[field]) : undefined"
      :aria-label="t(labels[field])"
      :placeholder="
        t(
          field === 'customerId'
            ? 'sales.allCustomers'
            : field === 'paymentTypeId'
              ? 'sales.allPaymentTypes'
              : 'pages.orders.allTables',
        )
      "
      :empty-text="
        t(
          field === 'customerId'
            ? 'sales.noCustomers'
            : field === 'paymentTypeId'
              ? 'sales.noMatchingPaymentTypes'
              : 'pages.orders.noMatchingTables',
        )
      "
      @update:model-value="updateText(field, String($event ?? ''))"
    />
    <Select
      v-else
      size="lg"
      variant="outline"
      class="w-full min-w-0"
      :model-value="textValue(field)"
      :options="choices[field]"
      :label="inModal ? t(labels[field]) : undefined"
      :aria-label="t(labels[field])"
      @update:model-value="updateText(field, String($event ?? ''))"
    >
      <template v-if="field === 'sort'" #prefix
        ><ArrowDownUp :size="16" aria-hidden="true"
      /></template>
    </Select>
  </div>
</template>

<script setup lang="ts">
import Combobox from "../../../components/DebouncedCombobox.vue";
import { Button, DateRangePicker, Select } from "frappe-ui";
import { ArrowDownUp, CalendarDays } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import {
  salesFilterLabels as labels,
  salesFilterWidths,
  type SalesFilterChoices,
  type SalesFilterKey,
  type SalesFilterValues,
} from "../salesFilters";
import { useSalesFilterFields } from "../composables/useSalesControls";
defineProps<{
  fields: SalesFilterKey[];
  choices: SalesFilterChoices;
  inModal?: boolean;
  inSheet?: boolean;
}>();
const model = defineModel<SalesFilterValues>({ required: true });
const { t } = useI18n();
const { textValue, updateDateRange, updateText } = useSalesFilterFields(model);
</script>
