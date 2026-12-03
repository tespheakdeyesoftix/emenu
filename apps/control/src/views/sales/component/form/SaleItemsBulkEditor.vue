<template>
  <ModalPanel
    :open="bulkEditorOpen"
    :title="t('saleForm.bulkEdit')"
    mobile-fullscreen
    @close="bulkEditorOpen = false"
  >
    <form
      id="sale-items-bulk-editor"
      class="space-y-5"
      @submit.prevent="applyBulkEdit"
    >
      <p class="m-0 text-sm text-ink-gray-6">
        {{ t("saleForm.bulkEditHelp", { count: selectedProducts.length }) }}
      </p>
      <fieldset :disabled="disabled" class="m-0 min-w-0 space-y-4 border-0 p-0">
        <div class="space-y-2">
          <Checkbox
            v-model="bulkDraft.applyQuantity"
            :label="t('saleDetail.invoiceQuantity')"
          />
          <TextInput
            v-if="bulkDraft.applyQuantity"
            v-model="bulkDraft.quantity"
            type="number"
            min="0.001"
            max="999"
            step="0.001"
            :aria-label="t('saleDetail.invoiceQuantity')"
            variant="outline"
          />
        </div>
        <div class="space-y-2">
          <Checkbox
            v-model="bulkDraft.applyPrice"
            :label="t('saleDetail.invoiceUnitPrice')"
            :disabled="!canChangePrice"
          />
          <TextInput
            v-if="bulkDraft.applyPrice"
            v-model="bulkDraft.price"
            type="number"
            min="0"
            :step="currency === 'USD' ? '0.01' : '1'"
            :aria-label="t('saleDetail.invoiceUnitPrice')"
            variant="outline"
          />
        </div>
        <div class="space-y-2">
          <Checkbox
            v-model="bulkDraft.applyDiscount"
            :label="t('sales.columns.discount')"
            :disabled="!discountableCount"
          />
          <div v-if="bulkDraft.applyDiscount" class="space-y-3">
            <div class="grid grid-cols-2 gap-3">
              <Select
                v-model="bulkDraft.discountMode"
                :label="t('saleForm.discountType')"
                :options="[
                  { value: 'amount', label: t('saleForm.discountAmount') },
                  { value: 'percent', label: t('saleForm.discountPercent') },
                ]"
                variant="outline"
              />
              <TextInput
                v-model="bulkDraft.discountValue"
                type="number"
                min="0"
                :max="bulkDraft.discountMode === 'percent' ? 100 : undefined"
                :step="
                  bulkDraft.discountMode === 'percent' || currency === 'USD'
                    ? '0.01'
                    : '1'
                "
                :label="t('saleForm.discountValue')"
                variant="outline"
              />
            </div>
            <TextInput
              v-model="bulkDraft.discountNote"
              :label="t('saleForm.discountNoteOptional')"
              :maxlength="250"
              variant="outline"
            />
            <p class="m-0 text-xs text-ink-gray-5">
              {{ t("saleForm.bulkDiscountHelp", { count: discountableCount }) }}
            </p>
          </div>
        </div>
        <div class="space-y-2">
          <Checkbox
            v-model="bulkDraft.applyNote"
            :label="t('saleForm.itemNote')"
          />
          <Textarea
            v-if="bulkDraft.applyNote"
            v-model="bulkDraft.note"
            :rows="3"
            :maxlength="500"
            :aria-label="t('saleForm.itemNote')"
            variant="outline"
          />
        </div>
      </fieldset>
      <p class="m-0 text-xs text-ink-gray-5">
        {{ t("saleForm.bulkEditRestrictions") }}
      </p>
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button
          type="button"
          variant="subtle"
          @click="bulkEditorOpen = false"
          >{{ t("common.cancel") }}</Button
        >
        <Button
          type="submit"
          form="sale-items-bulk-editor"
          variant="solid"
          :disabled="!bulkValid"
          >{{ t("saleForm.applyBulkEdit") }}</Button
        >
      </div>
    </template>
  </ModalPanel>
</template>
<script setup lang="ts">
import { Button, Checkbox, Select, Textarea, TextInput } from "frappe-ui";
import ModalPanel from "../../../../components/ModalPanel.vue";
import { useSaleFormContext } from "../../composables/useSaleForm";
import type { SaleItemsBulkActions } from "../../composables/useSaleItemsBulkActions";
const props = defineProps<{ actions: SaleItemsBulkActions }>();
const {
  bulkEditorOpen,
  bulkDraft,
  selectedProducts,
  bulkValid,
  canChangePrice,
  discountableCount,
  applyBulkEdit,
} = props.actions;
const { t, currency, disabled } = useSaleFormContext();
</script>
