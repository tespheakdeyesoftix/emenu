<template>
  <div class="space-y-4">
    <div
      v-for="row in bulk.editRows.value"
      :key="row.key"
      class="space-y-4 rounded-lg border border-outline-gray-2 p-4"
    >
      <div class="flex items-end gap-2">
        <Combobox
          :model-value="row.field || null"
          :options="bulk.fieldOptions(row)"
          :label="t('productBulkEdit.field')"
          :placeholder="t('productBulkEdit.chooseField')"
          :disabled="bulk.busy.value"
          variant="outline"
          size="lg"
          trigger="button"
          class="min-w-0 flex-1"
          @update:model-value="bulk.setEditField(row, String($event ?? ''))"
        />
        <Button
          icon="lucide-trash-2"
          variant="ghost"
          size="lg"
          :aria-label="t('productBulkEdit.removeField')"
          :disabled="bulk.busy.value || bulk.editRows.value.length === 1"
          @click="bulk.removeEdit(row.key)"
        />
      </div>
      <template v-for="metadata in [bulk.fieldMetadata(row)]" :key="row.field">
        <template v-if="metadata">
          <Checkbox
            v-if="metadata.type === 'boolean'"
            :model-value="Boolean(row.value)"
            :label="t('productBulkEdit.value')"
            :disabled="bulk.busy.value"
            @update:model-value="row.value = Boolean($event)"
          />
          <Combobox
            v-else-if="metadata.type === 'link'"
            :model-value="String(row.value) || null"
            :options="bulk.linkOptions(row)"
            :label="t('productBulkEdit.value')"
            :placeholder="t('productBulkEdit.chooseValue')"
            :disabled="bulk.busy.value"
            variant="outline"
            size="lg"
            trigger="button"
            @update:model-value="row.value = String($event ?? '')"
          />
          <Select
            v-else-if="metadata.type === 'select'"
            :model-value="String(row.value)"
            :options="bulk.valueOptions(row)"
            :label="t('productBulkEdit.value')"
            :disabled="bulk.busy.value"
            variant="outline"
            size="lg"
            @update:model-value="row.value = String($event ?? '')"
          />
          <Textarea
            v-else-if="metadata.type === 'textarea'"
            :model-value="String(row.value)"
            :label="t('productBulkEdit.value')"
            :disabled="bulk.busy.value"
            variant="outline"
            size="lg"
            :rows="4"
            @update:model-value="row.value = $event"
          />
          <TextInput
            v-else
            :model-value="String(row.value)"
            :type="metadata.type === 'number' ? 'number' : 'text'"
            :label="t('productBulkEdit.value')"
            :min="metadata.min"
            :max="metadata.max"
            :step="metadata.integer ? 1 : 'any'"
            :maxlength="metadata.maxLength"
            :required="metadata.required"
            :disabled="bulk.busy.value"
            variant="outline"
            size="lg"
            @update:model-value="row.value = String($event ?? '')"
          />
          <p v-if="metadata.nullable" class="text-xs text-ink-gray-5">
            {{ t("productBulkEdit.clearHelp") }}
          </p>
        </template>
      </template>
    </div>
    <Button
      variant="subtle"
      icon-left="lucide-plus"
      :disabled="bulk.busy.value || !bulk.canAddEdit.value"
      @click="bulk.addEdit"
      >{{ t("productBulkEdit.addField") }}</Button
    >
    <Alert
      theme="blue"
      :description="
        t('productBulkEdit.applyHelp', { count: bulk.selectedIds.value.length })
      "
    />
  </div>
</template>
<script setup lang="ts">
import Combobox from "../../../components/DebouncedCombobox.vue";
import {
  Alert,
  Button,
  Checkbox,
  Select,
  Textarea,
  TextInput,
} from "frappe-ui";
import { useI18n } from "vue-i18n";
import type { useProductBulkActions } from "../composables/useProductBulkActions";
defineProps<{ bulk: ReturnType<typeof useProductBulkActions> }>();
const { t } = useI18n();
</script>
