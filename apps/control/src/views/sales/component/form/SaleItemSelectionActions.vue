<template>
  <div
    v-if="selectedCount"
    class="mb-3 flex flex-wrap items-center gap-2 rounded-lg bg-surface-gray-1 p-2"
  >
    <span class="mr-auto text-sm font-medium text-ink-gray-7">{{
      t("saleForm.rowsSelected", { count: selectedCount })
    }}</span>
    <Button
      type="button"
      variant="subtle"
      icon-left="lucide-pencil"
      :disabled="disabled || !selectedProducts.length"
      @click="openBulkEditor"
      >{{ t("saleForm.bulkEdit") }}</Button
    >
    <Button
      type="button"
      variant="ghost"
      theme="red"
      icon-left="lucide-trash-2"
      :disabled="disabled"
      @click="deleteSelected"
      >{{ t("saleForm.deleteSelected") }}</Button
    >
    <Button
      v-if="selectedCount < draft.lines.length"
      type="button"
      variant="ghost"
      :disabled="disabled"
      @click="selectAll"
      >{{ t("saleForm.selectAllItems") }}</Button
    >
    <Button
      type="button"
      variant="ghost"
      icon="lucide-x"
      :disabled="disabled"
      :aria-label="t('saleForm.clearSelection')"
      @click="clearSelection"
    />
  </div>
</template>
<script setup lang="ts">
import { Button } from "frappe-ui";
import type { SaleItemsBulkActions } from "../../composables/useSaleItemsBulkActions";
import { useSaleFormContext } from "../../composables/useSaleForm";
const props = defineProps<{ actions: SaleItemsBulkActions }>();
const {
  selectedCount,
  selectedProducts,
  openBulkEditor,
  deleteSelected,
  selectAll,
  clearSelection,
} = props.actions;
const { t, disabled, draft } = useSaleFormContext();
</script>
