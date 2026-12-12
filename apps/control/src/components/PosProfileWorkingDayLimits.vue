<template>
  <fieldset class="rounded-xl border border-outline-gray-2 p-4">
    <legend class="px-1 text-sm font-semibold">
      {{ t("selling.workingDayLimitsTitle") }}
    </legend>
    <div class="grid items-start gap-4 sm:grid-cols-2">
      <div class="space-y-3 rounded-lg bg-surface-gray-1 p-3">
        <Checkbox
          :model-value="settings.working_day_warning_enabled"
          :label="t('selling.workingDayWarningEnabled')"
          @update:model-value="setWarning(Boolean($event))"
        />
        <TextInput
          v-if="settings.working_day_warning_enabled"
          :model-value="modelValue.working_day_warning_hours ?? 12"
          type="number"
          min="1"
          :max="maxHours"
          step="1"
          required
          :label="t('selling.workingDayLimitHours')"
          variant="outline"
          size="lg"
          @update:model-value="setHours('working_day_warning_hours', $event)"
        />
      </div>
      <div class="space-y-3 rounded-lg bg-surface-gray-1 p-3">
        <Checkbox
          :model-value="settings.working_day_stop_sales_enabled"
          :label="t('selling.workingDayStopSalesEnabled')"
          @update:model-value="setStopSales(Boolean($event))"
        />
        <TextInput
          v-if="settings.working_day_stop_sales_enabled"
          :model-value="modelValue.working_day_stop_sales_hours ?? 20"
          type="number"
          min="1"
          :max="maxHours"
          step="1"
          required
          :label="t('selling.workingDayLimitHours')"
          variant="outline"
          size="lg"
          @update:model-value="setHours('working_day_stop_sales_hours', $event)"
        />
      </div>
    </div>
    <p class="mb-0 mt-3 text-xs leading-5 text-ink-gray-6">
      {{ t("selling.workingDayLimitsHelp") }}
    </p>
  </fieldset>
</template>
<script setup lang="ts">
import { Checkbox, TextInput } from "frappe-ui";
import { useI18n } from "vue-i18n";
import type { ProfileConfig } from "../../../../shared/posProfile";
import { usePosWorkingDayLimits } from "../composables/usePosWorkingDayLimits";
const props = defineProps<{ modelValue: ProfileConfig }>();
const emit = defineEmits<{ "update:modelValue": [value: ProfileConfig] }>();
const { t } = useI18n();
const { settings, maxHours, setWarning, setStopSales, setHours } =
  usePosWorkingDayLimits(props, (value) => emit("update:modelValue", value));
</script>
