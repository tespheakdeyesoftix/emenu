<template>
  <fieldset
    v-if="components.length"
    class="m-0 min-w-0 rounded-lg border border-outline-gray-1 px-3 pb-3"
  >
    <legend class="px-1 text-sm font-medium">
      {{ t("payroll.payslipReport.visibleComponents") }}
    </legend>
    <div class="grid gap-x-4 gap-y-2 pt-1 sm:grid-cols-2">
      <Checkbox
        v-for="component in components"
        :key="component.code"
        :label="component.label"
        :model-value="!hiddenCodes.includes(component.code)"
        @update:model-value="toggle(component.code, Boolean($event))"
      />
    </div>
  </fieldset>
</template>

<script setup lang="ts">
import { Checkbox } from "frappe-ui";
import { useI18n } from "vue-i18n";

defineProps<{ components: { code: string; label: string }[] }>();
const hiddenCodes = defineModel<string[]>({ required: true });
const { t } = useI18n();

function toggle(code: string, visible: boolean) {
  hiddenCodes.value = visible
    ? hiddenCodes.value.filter((item) => item !== code)
    : [...hiddenCodes.value, code];
}
</script>
