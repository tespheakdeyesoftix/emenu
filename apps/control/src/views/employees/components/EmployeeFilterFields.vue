<template>
  <div
    v-for="field in fields"
    :key="field"
    class="min-w-0"
    :class="inModal ? 'w-full' : 'shrink-0'"
    :style="
      inModal ? undefined : { width: employeeFilterLayout[field].width + 'px' }
    "
  >
    <DateRangePicker
      v-if="field === 'joinDate'"
      v-model="model.joinDate"
      :open-on-focus="false"
      format="DD/MM/YYYY"
      size="lg"
      variant="outline"
      align="start"
      :typeable="!inSheet"
      class="w-full min-w-0"
      :label="inModal ? t('employee.joinDateRange') : undefined"
      :aria-label="t('employee.joinDateRange')"
      :placeholder="t('employee.joinDateRange')"
    >
      <template #prefix
        ><CalendarDays :size="16" aria-hidden="true"
      /></template>
      <template #actions="{ fromDate, clear }">
        <Button
          variant="ghost"
          :label="t('common.clear')"
          :disabled="!fromDate"
          @click="clear"
        />
      </template>
    </DateRangePicker>
    <Select
      v-else
      :model-value="model[field]"
      :options="choices[field]"
      size="lg"
      variant="outline"
      class="w-full min-w-0"
      :label="inModal ? t(employeeFilterLayout[field].label) : undefined"
      :aria-label="t(employeeFilterLayout[field].label)"
      @update:model-value="update(field, $event)"
    >
      <template v-if="field === 'sort'" #prefix
        ><ArrowDownUp :size="16" aria-hidden="true"
      /></template>
    </Select>
  </div>
</template>

<script setup lang="ts">
import { Button, DateRangePicker, Select, type SelectOption } from "frappe-ui";
import { ArrowDownUp, CalendarDays } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import {
  employeeListSorts,
  type EmployeeListSort,
} from "../../../../../../shared/employees";
import {
  employeeFilterLayout,
  type EmployeeFilterKey,
  type EmployeeFilters,
} from "../employeeListOptions";

type SelectField = Exclude<EmployeeFilterKey, "joinDate">;
defineProps<{
  fields: EmployeeFilterKey[];
  choices: Record<SelectField, SelectOption[]>;
  inModal?: boolean;
  inSheet?: boolean;
}>();
const model = defineModel<EmployeeFilters>({ required: true });
const { t } = useI18n();

function update(field: SelectField, value: unknown) {
  const text = String(value ?? "");
  if (field === "sort" && !employeeListSorts.includes(text as EmployeeListSort))
    return;
  model.value = { ...model.value, [field]: text };
}
</script>
