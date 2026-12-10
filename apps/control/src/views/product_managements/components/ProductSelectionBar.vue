<template>
  <div
    v-if="bulk.selectedIds.value.length"
    class="sticky z-20 mx-auto mt-4 flex w-full max-w-2xl flex-wrap items-center gap-3 rounded-xl border border-outline-gray-2 bg-surface-base px-4 py-3 shadow-2xl"
    :class="mobile ? 'bottom-24' : 'bottom-4'"
    role="region"
    :aria-label="t('productBulkEdit.selectionActions')"
  >
    <span class="mr-auto text-sm font-medium" aria-live="polite">{{
      t("productBulk.selected", { count: bulk.selectedIds.value.length })
    }}</span>
    <Dropdown :options="bulk.actionOptions.value" align="end"
      ><template #trigger
        ><Button
          variant="solid"
          icon-right="lucide-chevron-down"
          :disabled="disabled || bulk.busy.value"
          >{{ t("productBulkEdit.actions") }}</Button
        ></template
      ></Dropdown
    >
    <Button
      variant="ghost"
      :disabled="
        disabled ||
        bulk.busy.value ||
        bulk.selectedIds.value.length === rows.length
      "
      @click="bulk.selectedIds.value = rows.map((row) => row.id)"
      >{{ t("productBulkEdit.selectAll") }}</Button
    >
    <Button
      variant="ghost"
      icon="lucide-x"
      :aria-label="t('productBulkEdit.clearSelection')"
      :disabled="bulk.busy.value"
      @click="bulk.selectedIds.value = []"
    />
  </div>
</template>
<script setup lang="ts">
import { Button, Dropdown } from "frappe-ui";
import { useI18n } from "vue-i18n";
import type { ProductRow } from "../types";
import type { useProductBulkActions } from "../composables/useProductBulkActions";
defineProps<{
  bulk: ReturnType<typeof useProductBulkActions>;
  rows: ProductRow[];
  mobile: boolean;
  disabled: boolean;
}>();
const { t } = useI18n();
</script>
