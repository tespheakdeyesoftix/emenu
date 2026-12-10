<template>
  <ModalPanel
    :open="Boolean(bulk.action.value)"
    :title="bulk.title.value"
    :close-on-backdrop="!bulk.busy.value"
    @close="bulk.close"
  >
    <p class="mb-4 text-sm text-ink-gray-6">
      {{ t("productBulk.selected", { count: bulk.selectedIds.value.length }) }}
    </p>
    <Alert
      v-if="bulk.action.value === 'delete'"
      theme="amber"
      :description="t('productBulk.deleteWarning')"
    />
    <ProductBulkEditInput
      v-else-if="bulk.action.value === 'bulk-edit'"
      :bulk="bulk"
    />
    <template v-else>
      <TextInput
        v-model="bulk.search.value"
        type="search"
        size="lg"
        variant="outline"
        class="mb-4"
        :aria-label="t('common.search')"
        :placeholder="t('common.search')"
      />
      <Tree
        v-if="
          bulk.action.value === 'assign-menu' ||
          bulk.action.value === 'remove-menu'
        "
        v-model:expanded="bulk.expanded.value"
        :nodes="bulk.menuNodes.value"
        guides="lines"
      >
        <template #item-label="{ node }"
          ><div @click.stop @keydown.stop>
            <Checkbox
              :label="node.label"
              :disabled="bulk.busy.value"
              :model-value="bulk.targetIds.value.includes(String(node.key))"
              @update:model-value="
                bulk.toggle(String(node.key), Boolean($event))
              "
            /></div
        ></template>
      </Tree>
      <div v-else class="max-h-80 space-y-3 overflow-auto">
        <Checkbox
          v-for="printer in bulk.printers.value"
          :key="printer.id"
          :label="printer.name + ' · ' + printer.type"
          :disabled="bulk.busy.value"
          :model-value="bulk.targetIds.value.includes(printer.id)"
          @update:model-value="bulk.toggle(printer.id, Boolean($event))"
        />
      </div>
      <p
        v-if="
          bulk.action.value === 'assign-menu' ||
          bulk.action.value === 'remove-menu'
            ? !bulk.menuNodes.value.length
            : !bulk.printers.value.length
        "
        class="text-sm text-ink-gray-5"
      >
        {{ t("productManagement.noFilterMatches") }}
      </p>
    </template>
    <Alert
      v-if="bulk.error.value"
      class="mt-4"
      theme="red"
      :title="bulk.error.value"
    />
    <template #footer
      ><div class="flex justify-end gap-2">
        <Button :disabled="bulk.busy.value" @click="bulk.close">{{
          t("common.cancel")
        }}</Button><Button
          variant="solid"
          :theme="bulk.action.value === 'delete' ? 'red' : 'gray'"
          :loading="bulk.busy.value"
          :disabled="
            bulk.action.value === 'bulk-edit'
              ? !bulk.canEdit.value
              : bulk.action.value !== 'delete' && !bulk.targetIds.value.length
          "
          @click="bulk.submit"
          >{{ t("productBulk.apply") }}</Button
        >
      </div></template
    >
  </ModalPanel>
</template>
<script setup lang="ts">
import { Alert, Button, Checkbox, TextInput, Tree } from "frappe-ui";
import { useI18n } from "vue-i18n";
import ModalPanel from "../../../components/ModalPanel.vue";
import ProductBulkEditInput from "./ProductBulkEditInput.vue";
import type { useProductBulkActions } from "../composables/useProductBulkActions";
defineProps<{ bulk: ReturnType<typeof useProductBulkActions> }>();
const { t } = useI18n();
</script>
