<template>
  <tr
    class="grid grid-cols-[minmax(0,1fr)_minmax(0,1fr)_5rem] border-b border-outline-gray-1 align-top last:border-b-0 sm:table-row"
  >
    <td class="hidden p-2 pt-3 text-ink-gray-5 sm:table-cell">
      <div class="flex items-center gap-2">
        <Checkbox
          :model-value="selected"
          :disabled="disabled"
          :aria-label="t('saleForm.selectRow', { row: index + 1 })"
          @update:model-value="emit('select', Boolean($event))"
        />
        <span>{{ index + 1 }}</span>
      </div>
    </td>
    <td class="col-span-2 min-w-0 p-2">
      <div class="flex min-w-0 items-start gap-2">
        <Checkbox
          class="mt-2 sm:hidden"
          :model-value="selected"
          :disabled="disabled"
          :aria-label="t('saleForm.selectRow', { row: index + 1 })"
          @update:model-value="emit('select', Boolean($event))"
        />
        <SaleItemDescription class="min-w-0 flex-1" :line="line" />
      </div>
    </td>
    <td class="row-start-2 p-2">
      <span class="mb-1 block text-xs text-ink-gray-5 sm:hidden">{{
        t("saleDetail.invoiceQuantity")
      }}</span>
      <TextInput
        v-model="line.quantity"
        type="number"
        min="0.001"
        max="999"
        step="0.001"
        variant="outline"
        size="md"
        class="w-full [&_input]:text-right [&_input]:tabular-nums"
        :disabled="disabled || !line.productId"
        :aria-label="t('saleForm.quantityFor', { row: index + 1 })"
      />
    </td>
    <td class="row-start-2 p-2">
      <span class="mb-1 block text-xs text-ink-gray-5 sm:hidden">{{
        t("saleDetail.invoiceUnitPrice")
      }}</span>
      <TextInput
        :model-value="line.isFree ? 0 : line.price"
        type="number"
        min="0"
        :step="currency === 'USD' ? '0.01' : '1'"
        variant="outline"
        size="md"
        class="w-full [&_input]:text-right [&_input]:tabular-nums"
        :disabled="disabled || !line.productId || line.isFree"
        :aria-label="t('saleForm.priceFor', { row: index + 1 })"
        @update:model-value="changePrice(line, $event)"
      />
    </td>
    <td
      class="col-span-2 row-start-3 min-w-[10rem] p-2 text-sm tabular-nums text-ink-gray-6 sm:text-right"
    >
      <span class="mb-1 block text-xs text-ink-gray-5 sm:hidden">{{
        t("sales.columns.discount")
      }}</span>
      <SaleLineDiscountInput :line="line" :index="index" />
    </td>
    <td
      class="col-start-3 row-start-2 p-2 text-right font-semibold tabular-nums text-ink-gray-9 sm:pt-3"
    >
      <span class="mb-2 block text-xs font-normal text-ink-gray-5 sm:hidden">{{
        t("saleDetail.invoiceAmount")
      }}</span>
      {{ lineQuote(line) ? money(lineQuote(line)!.total_minor) : "—" }}
    </td>
    <td class="col-start-3 row-start-1 p-2">
      <div class="flex justify-end gap-1">
        <Button
          type="button"
          variant="ghost"
          icon="lucide-pencil"
          :disabled="disabled || !line.productId"
          :aria-label="t('saleForm.editRow', { row: index + 1 })"
          :title="t('saleForm.editItem')"
          @click="editItem(line)"
        />
        <Button
          type="button"
          variant="ghost"
          theme="red"
          icon="lucide-trash-2"
          :disabled="disabled"
          :aria-label="t('saleForm.removeRow', { row: index + 1 })"
          :title="t('saleForm.removeItem')"
          @click="removeLine(line.key)"
        />
      </div>
    </td>
  </tr>
</template>
<script setup lang="ts">
import { Button, Checkbox, TextInput } from "frappe-ui";
import type { SaleFormLine } from "../../saleForm";
import { useSaleFormContext } from "../../composables/useSaleForm";
import SaleItemDescription from "./SaleItemDescription.vue";
import SaleLineDiscountInput from "./SaleLineDiscountInput.vue";
defineProps<{ line: SaleFormLine; index: number; selected: boolean }>();
const emit = defineEmits<{ select: [value: boolean] }>();
const {
  t,
  currency,
  disabled,
  money,
  lineQuote,
  removeLine,
  editItem,
  changePrice,
} = useSaleFormContext();
</script>
