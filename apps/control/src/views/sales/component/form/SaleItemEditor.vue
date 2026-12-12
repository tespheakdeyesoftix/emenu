<template>
  <ModalPanel
    :open="itemEditorOpen"
    :title="t('saleForm.editItem')"
    size="large"
    mobile-fullscreen
    @close="closeItemEditor"
  >
    <LoadingText v-if="itemLoading" :text="t('common.loading')" />
    <Alert v-if="itemError" theme="red" :title="itemError" />
    <form
      v-if="itemDraft"
      id="sale-item-editor"
      class="space-y-5"
      @submit.prevent="applyItemEdit"
    >
      <div class="border-b border-outline-gray-1 pb-3">
        <h3 class="m-0 text-lg font-semibold text-ink-gray-9">
          {{ itemDraft.productName }}
        </h3>
        <p class="mb-0 mt-1 text-sm text-ink-gray-5">
          {{ itemDraft.productCode }}
        </p>
      </div>
      <div class="grid gap-4 sm:grid-cols-2">
        <TextInput
          v-if="itemDraft.product?.is_open_product"
          v-model="itemDraft.productName"
          :label="t('saleForm.productName')"
          variant="outline"
          size="lg"
          :maxlength="250"
        />
        <TextInput
          v-model="itemDraft.quantity"
          type="number"
          min="0.001"
          max="999"
          step="0.001"
          :label="t('saleDetail.invoiceQuantity')"
          variant="outline"
          size="lg"
        />
        <Select
          v-if="itemDraft.product?.portions.length"
          :model-value="itemDraft.portionId"
          :label="t('saleForm.portion')"
          :options="
            itemDraft.product.portions.map((portion) => ({
              value: portion.id,
              label: salePortionLabel(portion, t('saleForm.normalPortion')),
            }))
          "
          variant="outline"
          size="lg"
          @update:model-value="selectPortion(itemDraft, String($event || ''))"
        />
        <TextInput
          v-model="itemDraft.unit"
          :label="t('saleForm.unit')"
          variant="outline"
          size="lg"
          :maxlength="40"
        />
        <TextInput
          :model-value="itemDraft.price"
          type="number"
          min="0"
          :step="currency === 'USD' ? '0.01' : '1'"
          :label="t('saleDetail.invoiceUnitPrice') + ' (' + currency + ')'"
          variant="outline"
          size="lg"
          :disabled="itemDraft.isFree"
          @update:model-value="changePrice(itemDraft, $event)"
        />
        <TextInput
          v-if="itemDraft.basePriceOverride != null"
          v-model="itemDraft.priceReason"
          :label="t('saleDetail.priceReason')"
          variant="outline"
          size="lg"
          :maxlength="250"
        />
      </div>
      <div class="rounded-lg border border-outline-gray-1 p-4">
        <Checkbox
          :model-value="itemDraft.isFree"
          :label="t('saleDetail.complimentary')"
          @update:model-value="setItemFree(Boolean($event))"
        />
        <TextInput
          v-if="itemDraft.isFree"
          v-model="itemDraft.freeReason"
          class="mt-3"
          :label="t('saleDetail.freeReason')"
          variant="outline"
          :maxlength="250"
        />
      </div>
      <div v-if="!itemDraft.isFree" class="grid gap-4 sm:grid-cols-2">
        <Select
          :model-value="itemDiscountMode"
          :label="t('saleForm.discountType')"
          :options="[
            { value: 'amount', label: t('saleForm.discountAmount') },
            { value: 'percent', label: t('saleForm.discountPercent') },
          ]"
          variant="outline"
          @update:model-value="setItemDiscountMode(String($event))"
        />
        <TextInput
          v-if="itemDiscountMode === 'percent'"
          :model-value="itemDraft.discountPercent"
          type="number"
          min="0"
          max="100"
          step="0.01"
          :label="t('saleForm.discountPercent')"
          variant="outline"
          @update:model-value="setItemDiscountPercent"
        />
        <TextInput
          v-else
          :model-value="itemDraft.discount"
          type="number"
          min="0"
          :step="currency === 'USD' ? '0.01' : '1'"
          :label="t('sales.columns.discount') + ' (' + currency + ')'"
          variant="outline"
          @update:model-value="changeDiscount(itemDraft, $event)"
        />
        <TextInput
          v-if="Number(itemDraft.discount) || itemDraft.discountBps"
          v-model="itemDraft.discountNote"
          :label="t('saleForm.discountNote')"
          variant="outline"
          :maxlength="250"
          class="sm:col-span-2"
        />
      </div>
      <SaleItemOptions :line="itemDraft" />
      <TextInput
        v-if="itemDraft.serviceDurationMin"
        :model-value="
          t('portions.durationShort', { minutes: itemDraft.serviceDurationMin })
        "
        :label="t('saleForm.serviceDuration')"
        readonly
        variant="outline"
      />
      <SaleItemEmployeeAssignments
        v-if="itemDraft.requireSelectEmployee || itemDraft.commissions?.length"
        :line="itemDraft"
      />
      <Textarea
        v-model="itemDraft.note"
        :label="t('sales.columns.note')"
        variant="outline"
        :rows="3"
        :maxlength="500"
      />
      <p v-if="!itemValid" class="m-0 text-sm text-ink-gray-5">
        {{ t("saleForm.completeItems") }}
      </p>
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button type="button" variant="subtle" @click="closeItemEditor">{{
          t("common.cancel")
        }}</Button>
        <Button
          type="submit"
          form="sale-item-editor"
          variant="solid"
          :disabled="!itemValid || itemLoading"
          >{{ t("saleForm.applyItem") }}</Button
        >
      </div>
    </template>
  </ModalPanel>
</template>
<script setup lang="ts">
import {
  Alert,
  Button,
  Checkbox,
  LoadingText,
  Select,
  Textarea,
  TextInput,
} from "frappe-ui";
import ModalPanel from "../../../../components/ModalPanel.vue";
import { useSaleFormContext } from "../../composables/useSaleForm";
import SaleItemOptions from "./SaleItemOptions.vue";
import SaleItemEmployeeAssignments from "./SaleItemEmployeeAssignments.vue";
import { salePortionLabel } from "../../saleEmployeeAssignments";
const {
  t,
  currency,
  itemDraft,
  itemLoading,
  itemError,
  itemEditorOpen,
  itemValid,
  itemDiscountMode,
  closeItemEditor,
  applyItemEdit,
  setItemFree,
  setItemDiscountPercent,
  setItemDiscountMode,
  selectPortion,
  changePrice,
  changeDiscount,
} = useSaleFormContext();
</script>
