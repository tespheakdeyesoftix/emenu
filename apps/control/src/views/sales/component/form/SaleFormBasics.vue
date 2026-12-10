<template>
  <section
    :aria-label="t('saleForm.saleInformation')"
    class="grid items-start gap-4 sm:grid-cols-2 lg:grid-cols-3"
  >
    <Combobox
      v-model="draft.customerId"
      :options="customerChoices"
      :label="t('selling.customer')"
      :placeholder="t('saleForm.chooseCustomer')"
      :empty-text="t('sales.noCustomers')"
      variant="outline"
      size="md"
      :disabled="disabled"
      :class="{ 'lg:col-span-2': options.branches.length < 2 }"
    />
    <DatePicker
      v-model="draft.postingDate"
      :open-on-focus="false"
      :label="t('saleForm.invoiceDate')"
      format="DD/MM/YYYY"
      placeholder="DD/MM/YYYY"
      variant="outline"
      size="md"
      :disabled="disabled || Boolean(draft.workingDayId)"
      :clearable="false"
    />
    <Select
      v-if="options.branches.length > 1"
      :model-value="draft.branchId"
      :options="branchChoices"
      :label="t('sales.columns.branch')"
      variant="outline"
      size="md"
      :disabled="editing || disabled"
      @update:model-value="changeBranch(String($event || ''))"
    />
  </section>
</template>
<script setup lang="ts">
import Combobox from "../../../../components/DebouncedCombobox.vue";
import { DatePicker, Select } from "frappe-ui";
import { useSaleFormContext } from "../../composables/useSaleForm";
const {
  t,
  draft,
  options,
  disabled,
  editing,
  customerChoices,
  branchChoices,
  changeBranch,
} = useSaleFormContext();
</script>
