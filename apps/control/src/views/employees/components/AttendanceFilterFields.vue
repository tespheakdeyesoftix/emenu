<template>
  <DatePicker
    :model-value="model.workDate"
    :open-on-focus="false"
    :label="labeled ? t('attendance.workDate') : undefined"
    :aria-label="t('attendance.workDate')"
    :placeholder="t('attendance.workDate')"
    :typeable="!inSheet"
    format="DD/MM/YYYY"
    align="start"
    size="lg"
    variant="outline"
    :class="labeled ? 'w-full' : 'w-44 shrink-0'"
    @update:model-value="model = { ...model, workDate: $event || today }"
  >
    <template #prefix><CalendarDays :size="16" aria-hidden="true" /></template>
  </DatePicker>
  <Select
    v-if="branches.length > 1"
    :model-value="model.branchId"
    :options="branches"
    :label="labeled ? t('employee.branch') : undefined"
    :aria-label="t('employee.branch')"
    :class="labeled ? 'w-full' : 'w-40 shrink-0'"
    size="lg"
    variant="outline"
    @update:model-value="model = { ...model, branchId: String($event ?? '') }"
  />
  <Select
    :model-value="model.status"
    :options="statusOptions"
    :label="labeled ? t('employee.status') : undefined"
    :aria-label="t('employee.status')"
    :class="labeled ? 'w-full' : 'w-36 shrink-0'"
    size="lg"
    variant="outline"
    @update:model-value="model = { ...model, status: String($event ?? '') }"
  />
</template>

<script setup lang="ts">
import { DatePicker, Select, type SelectOption } from "frappe-ui";
import { CalendarDays } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import type { AttendanceFilters } from "../composables/useAttendanceRegister";

defineProps<{
  today: string;
  branches: SelectOption[];
  statusOptions: SelectOption[];
  labeled?: boolean;
  inSheet?: boolean;
}>();
const model = defineModel<AttendanceFilters>({ required: true });
const { t } = useI18n();
</script>
