<template>
  <div class="flex min-w-0 flex-wrap items-center gap-3">
    <Select
      v-if="mobile"
      v-model="group"
      :aria-label="t('saleSummary.groupBy')"
      :options="options"
      size="lg"
      variant="outline"
      class="w-full sm:w-auto sm:min-w-48"
    >
      <template #prefix
        ><span class="text-ink-gray-5">{{
          t("saleSummary.groupBy")
        }}</span></template
      >
    </Select>
    <template v-else>
      <span class="shrink-0 text-sm font-medium text-slate-500">{{
        t("saleSummary.groupBy")
      }}</span>
      <div
        class="flex flex-wrap gap-2"
        role="group"
        :aria-label="t('saleSummary.groupBy')"
      >
        <Button
          v-for="option in options"
          :key="option.value"
          :variant="group === option.value ? 'solid' : 'outline'"
          :theme="group === option.value ? 'green' : 'gray'"
          size="md"
          class="!rounded-full px-4"
          :aria-pressed="group === option.value"
          @click="group = option.value"
          >{{ option.label }}</Button
        >
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { Button, Select } from "frappe-ui";
import { useI18n } from "vue-i18n";
import type { PayrollSummaryGroup } from "../../../../../../../shared/payrollSummaryReport";

defineProps<{
  mobile: boolean;
  options: { value: PayrollSummaryGroup; label: string }[];
}>();
const group = defineModel<PayrollSummaryGroup>({ required: true });
const { t } = useI18n();
</script>
