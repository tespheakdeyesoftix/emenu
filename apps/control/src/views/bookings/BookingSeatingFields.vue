<script setup lang="ts">
import { computed } from "vue";
import { MultiSelect, Select } from "frappe-ui";
import { useBookingText } from "./bookingLabels";
import type { BookingEditorState } from "./useBookingEditor";

const { editor } = defineProps<{ editor: BookingEditorState }>();
const { form, tables, seated, readOnly, saving } = editor;
const { t } = useBookingText();
const extras = computed(() =>
  tables.value.filter((table) => table.value !== form.tableId),
);
</script>

<template>
  <div class="grid gap-4 pb-1">
    <div class="grid gap-3 sm:grid-cols-2">
      <Select
        v-model="form.tableId"
        size="lg"
        variant="outline"
        :disabled="readOnly || saving || seated"
        :label="t('Primary table', 'តុចម្បង')"
        :options="[
          { value: '', label: t('Unassigned', 'មិនទាន់មានតុ') },
          ...tables,
        ]"
      />
      <MultiSelect
        :model-value="form.extraTables"
        size="lg"
        variant="outline"
        :disabled="seated || !form.tableId"
        :options="extras"
        :label="t('Additional tables', 'តុបន្ថែម')"
        :placeholder="t('Select tables', 'ជ្រើសរើសតុ')"
        @update:model-value="form.extraTables = $event.map(String)"
      />
    </div>
  </div>
</template>
