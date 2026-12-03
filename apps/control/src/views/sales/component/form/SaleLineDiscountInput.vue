<template>
  <div class="flex min-w-0 items-start gap-1">
    <Select
      :model-value="line.discountMode"
      :options="[
        { value: 'amount', label: currency === 'USD' ? '$' : '៛' },
        { value: 'percent', label: '%' },
      ]"
      :aria-label="t('saleForm.discountTypeFor', { row: index + 1 })"
      variant="outline"
      size="md"
      class="w-14 shrink-0"
      :disabled="
        disabled ||
        !line.productId ||
        line.isFree ||
        line.product?.allow_discount === false
      "
      @update:model-value="setLineDiscountMode(line, String($event))"
    />
    <TextInput
      :model-value="
        line.discountMode === 'percent' ? line.discountPercent : line.discount
      "
      type="number"
      min="0"
      :max="line.discountMode === 'percent' ? 100 : undefined"
      :step="
        line.discountMode === 'percent' || currency === 'USD' ? '0.01' : '1'
      "
      :aria-label="t('saleForm.discountFor', { row: index + 1 })"
      variant="outline"
      size="md"
      class="min-w-0 flex-1 [&_input]:text-right [&_input]:tabular-nums"
      :disabled="
        disabled ||
        !line.productId ||
        line.isFree ||
        line.product?.allow_discount === false
      "
      @update:model-value="changeLineDiscount(line, $event)"
    />
  </div>
</template>
<script setup lang="ts">
import { Select, TextInput } from "frappe-ui";
import type { SaleFormLine } from "../../saleForm";
import { useSaleFormContext } from "../../composables/useSaleForm";
defineProps<{ line: SaleFormLine; index: number }>();
const { t, currency, disabled, setLineDiscountMode, changeLineDiscount } =
  useSaleFormContext();
</script>
