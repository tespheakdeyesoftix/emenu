<template>
  <Dialog
    v-model:open="open"
    :title="t('saleSummary.print.options')"
    size="lg"
    @after-leave="$emit('closed')"
  >
    <p class="mb-5 text-sm text-slate-500">{{ t("saleSummary.print.help") }}</p>
    <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
      <Switch
        v-for="key in sections"
        :key="key"
        :model-value="options[key]"
        :label="t('saleSummary.print.' + key)"
        :disabled="busy"
        @update:model-value="options[key] = $event"
      />
    </div>
    <slot />
    <fieldset class="mt-6 border-t border-slate-100 pt-4">
      <legend class="px-1 text-sm font-semibold">
        {{ t("saleSummary.print.columns") }}
      </legend>
      <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
        <Checkbox
          v-for="column in columns"
          :key="column.key"
          :model-value="options.columns.includes(column.key)"
          :label="column.label"
          :disabled="busy"
          @update:model-value="$emit('column', column.key, Boolean($event))"
        />
      </div>
    </fieldset>
    <p
      v-if="!options.columns.length"
      role="alert"
      class="mt-4 text-sm text-amber-700"
    >
      {{ t("saleSummary.print.selectColumn") }}
    </p>
    <p
      v-if="error"
      role="alert"
      class="mt-4 rounded-lg bg-red-50 p-3 text-sm text-red-700"
    >
      {{ error }}
    </p>
    <p v-if="busy" role="status" class="mt-4 text-sm text-slate-500">
      {{ t("saleSummary.print.preparing") }}
    </p>
    <div class="mt-6 flex justify-end gap-2">
      <Button variant="outline" @click="open = false">{{
        t("common.cancel")
      }}</Button>
      <Button
        variant="solid"
        theme="green"
        icon-left="lucide-printer"
        :loading="busy"
        :disabled="!options.columns.length"
        @click="$emit('print')"
        >{{ t("saleSummary.print.action") }}</Button
      >
    </div>
  </Dialog>
</template>
<script setup lang="ts">
import { Button, Checkbox, Dialog, Switch } from "frappe-ui";
import { useI18n } from "vue-i18n";
import type { SaleSummaryPrintOptions } from "../services/saleSummaryPrintHtml";
defineProps<{
  options: SaleSummaryPrintOptions;
  columns: { key: string; label: string }[];
  busy: boolean;
  error: string;
}>();
const open = defineModel<boolean>("open", { required: true });
defineEmits<{
  column: [key: string, visible: boolean];
  print: [];
  closed: [];
}>();
const sections = ["header", "filters", "kpis", "chart", "footer"] as const;
const { t } = useI18n();
</script>
