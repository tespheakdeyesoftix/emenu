<template>
  <Dialog
    v-model:open="open"
    :title="title || t('saleSummary.showHideColumns')"
    size="lg"
    @after-leave="$emit('closed')"
  >
    <div class="space-y-5">
      <fieldset
        v-for="group in groups"
        v-show="group.columns.length"
        :key="group.label"
        class="rounded-xl border border-outline-gray-2 px-4 pb-4 pt-2"
      >
        <legend class="px-1 text-sm font-semibold">{{ group.label }}</legend>
        <Checkbox
          :label="t('payrollSummary.selectAllColumns', { group: group.label })"
          :model-value="allVisible(group)"
          :indeterminate="
            !allVisible(group) &&
            group.columns.some(({ key }) => visible.includes(key))
          "
          :disabled="
            allVisible(group) && group.columns.length === visible.length
          "
          @update:model-value="
            $emit(
              'toggle',
              group.columns.map(({ key }) => key),
              Boolean($event),
            )
          "
        />
        <div
          class="mt-3 grid gap-3 border-t border-outline-gray-1 pt-3 sm:grid-cols-2"
        >
          <Checkbox
            v-for="column in group.columns"
            :key="column.key"
            :label="column.label"
            :model-value="visible.includes(column.key)"
            :disabled="visible.length === 1 && visible.includes(column.key)"
            @update:model-value="$emit('toggle', [column.key], Boolean($event))"
          />
        </div>
      </fieldset>
    </div>
    <template #actions>
      <Button variant="solid" @click="open = false">{{
        t("common.close")
      }}</Button>
    </template>
  </Dialog>
</template>

<script setup lang="ts">
import { Button, Checkbox, Dialog } from "frappe-ui";
import { useI18n } from "vue-i18n";

type ColumnGroup = { label: string; columns: { key: string; label: string }[] };
const props = defineProps<{ groups: ColumnGroup[]; visible: string[]; title?: string }>();
const open = defineModel<boolean>("open", { required: true });
defineEmits<{ toggle: [keys: string[], visible: boolean]; closed: [] }>();
const { t } = useI18n();
const allVisible = (group: ColumnGroup) =>
  group.columns.every(({ key }) => props.visible.includes(key));
</script>
