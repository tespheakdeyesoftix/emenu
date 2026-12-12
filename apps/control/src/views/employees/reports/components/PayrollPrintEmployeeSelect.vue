<template>
  <MultiSelect
    v-if="employees.length > 1"
    class="min-w-0"
    :model-value="selected"
    :options="employees"
    :label="t('payroll.employees')"
    :placeholder="t('payroll.allEmployees')"
    variant="outline"
    size="lg"
    side="bottom"
    align="start"
    @update:model-value="selected = $event.map(String)"
  >
    <template #summary="{ selectedOptions, summary }">
      {{
        selectedOptions.length > 1
          ? t("payroll.payslipReport.employeesSelected", {
              count: selectedOptions.length,
            })
          : summary
      }}
    </template>
    <template v-if="selected.length" #footer="{ clear, close }">
      <div class="border-t border-outline-gray-1 px-2 py-1.5">
        <Button
          variant="ghost"
          :label="t('payroll.allEmployees')"
          @click="
            clear();
            close();
          "
        />
      </div>
    </template>
  </MultiSelect>
</template>

<script setup lang="ts">
import { Button, MultiSelect } from "frappe-ui";
import { useI18n } from "vue-i18n";

defineProps<{ employees: { label: string; value: string }[] }>();
const selected = defineModel<string[]>({ required: true });
const { t } = useI18n();
</script>
