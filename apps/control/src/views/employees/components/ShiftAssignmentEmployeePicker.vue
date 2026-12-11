<template>
  <fieldset class="min-w-0 space-y-3" :disabled="disabled">
    <legend class="mb-2 text-sm font-medium">
      {{ t("attendance.selectEmployeesForShifts") }}
    </legend>
    <TextInput
      v-model="query"
      type="search"
      variant="outline"
      :placeholder="t('attendance.findEmployee')"
      :aria-label="t('attendance.findEmployee')"
      :maxlength="120"
      :disabled="disabled"
    >
      <template #prefix><Search :size="16" aria-hidden="true" /></template>
    </TextInput>
    <div class="flex flex-wrap items-center justify-between gap-2">
      <span class="text-sm text-ink-gray-6" aria-live="polite">{{
        allEmployees
          ? excludedIds.length
            ? t("attendance.allEmployeesExcept", { count: excludedIds.length })
            : t("attendance.allEmployeesSelected")
          : t("attendance.selected", { count: selected.length })
      }}</span>
      <Button
        type="button"
        size="sm"
        variant="outline"
        :label="
          t(
            allEmployees
              ? 'attendance.clearEmployeeSelection'
              : 'attendance.selectAllBranchEmployees',
          )
        "
        :disabled="
          disabled || (!allEmployees && (loading || (!people.length && !query)))
        "
        @click="emit('selectAll')"
      />
    </div>
    <p v-if="atLimit" class="m-0 text-sm text-ink-gray-6">
      {{ t("attendance.bulkShiftLimit", { count: maxBulkShiftEmployees }) }}
    </p>
    <ul
      v-if="selected.length"
      class="m-0 flex max-h-24 list-none flex-wrap gap-2 overflow-auto p-0"
    >
      <li v-for="employee in selected" :key="employee.id" class="max-w-full">
        <Button
          size="sm"
          variant="subtle"
          icon-right="lucide-x"
          :label="employee.name"
          :aria-label="
            t('attendance.removeSelectedEmployee', {
              name: employee.name,
              code: employee.code,
            })
          "
          :disabled="disabled"
          @click="emit('toggle', employee, false)"
        />
      </li>
    </ul>
    <div class="rounded-6 border border-outline-gray-2" :aria-busy="loading">
      <LoadingText
        v-if="loading"
        class="p-3"
        :text="t('common.loading')"
        role="status"
      />
      <p
        v-else-if="!people.length && !error"
        class="m-0 p-3 text-sm text-ink-gray-6"
      >
        {{ t("attendance.noEligibleEmployees") }}
      </p>
      <ul
        v-else-if="people.length"
        class="m-0 max-h-52 list-none divide-y divide-outline-gray-1 overflow-auto p-0"
      >
        <li v-for="employee in people" :key="employee.id" class="px-3 py-2">
          <Checkbox
            :label="`${employee.name} · ${employee.code}`"
            :model-value="
              allEmployees
                ? !excluded.has(employee.id)
                : selectedIds.has(employee.id)
            "
            :disabled="disabled || (atLimit && !selectedIds.has(employee.id))"
            @update:model-value="emit('toggle', employee, Boolean($event))"
          />
        </li>
      </ul>
      <div
        v-if="page > 1 || hasMore"
        class="flex flex-wrap items-center justify-end gap-2 border-t border-outline-gray-1 p-2"
      >
        <Button
          size="sm"
          :label="t('pages.orders.previous')"
          :disabled="page === 1 || loading || disabled"
          @click="page--"
        />
        <Button
          size="sm"
          :label="t('pages.orders.next')"
          :disabled="!hasMore || loading || disabled"
          @click="page++"
        />
      </div>
    </div>
  </fieldset>
</template>

<script setup lang="ts">
import { Button, Checkbox, LoadingText, TextInput } from "frappe-ui";
import { Search } from "lucide-vue-next";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import { maxBulkShiftEmployees } from "../../../../../../shared/employeeAttendance";
import type { EmployeeReference } from "../../../../../../shared/employees";

const props = defineProps<{
  people: EmployeeReference[];
  selected: EmployeeReference[];
  allEmployees: boolean;
  excludedIds: string[];
  loading: boolean;
  error: string;
  hasMore: boolean;
  disabled: boolean;
}>();
const emit = defineEmits<{
  toggle: [employee: EmployeeReference, checked: boolean];
  selectAll: [];
}>();
const query = defineModel<string>("query", { required: true });
const page = defineModel<number>("page", { required: true });
const { t } = useI18n();
const selectedIds = computed(
  () => new Set(props.selected.map((employee) => employee.id)),
);
const excluded = computed(() => new Set(props.excludedIds));
const atLimit = computed(
  () => !props.allEmployees && props.selected.length >= maxBulkShiftEmployees,
);
</script>
