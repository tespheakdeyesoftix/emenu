<template>
  <ModalPanel
    :open="true"
    :title="payslip.employeeName"
    size="wide"
    mobile-fullscreen
    :close-on-backdrop="!saving"
    @close="!saving && emit('close')"
  >
    <p class="mb-3 mt-0 text-sm text-ink-gray-6">
      {{ payrollPeriod(run) }} · {{ payslip.branchName }}
    </p>
    <LoadingText v-if="loading" :text="t('common.loading')" />
    <Alert
      v-if="error || saveError"
      theme="red"
      :title="error || saveError"
      role="alert"
      class="mb-3"
    />
    <form
      v-if="allowAdjust && selectedDays.length"
      class="mb-3 flex flex-wrap items-center gap-2 rounded-lg border border-outline-gray-1 bg-surface-gray-1 p-3"
      @submit.prevent="applyBulk"
    >
      <span class="me-1 text-sm font-medium">{{
        t(
          "payroll.attendanceDatesSelected",
          { count: selectedDays.length },
          selectedDays.length,
        )
      }}</span>
      <template v-if="compatibleShifts.length">
        <Select
          v-model="bulkShift"
          :options="shiftOptions"
          :aria-label="t('payroll.chooseAttendanceShift')"
          :disabled="busy"
        />
        <Select
          v-model="bulkMark"
          :options="markOptions"
          :aria-label="t('payroll.chooseAttendanceMark')"
          :disabled="busy"
        />
        <Button
          type="submit"
          variant="solid"
          :label="t('payroll.applyAttendance')"
          :disabled="busy || !bulkRows.length"
          :loading="saving && !activeCell"
        />
      </template>
      <p v-else class="m-0 text-sm text-ink-gray-6">
        {{ t("payroll.noCommonAttendanceShift") }}
      </p>
      <Button
        type="button"
        variant="ghost"
        :label="t('common.clear')"
        :disabled="busy"
        @click="toggleAll(false)"
      />
    </form>
    <div
      v-if="data"
      class="overflow-x-auto rounded-xl border border-outline-gray-1"
    >
      <table class="w-full text-start text-sm">
        <thead class="bg-surface-gray-1">
          <tr>
            <th
              v-if="allowAdjust"
              scope="col"
              class="w-10 px-3 py-2 text-start"
            >
              <Checkbox
                :model-value="allSelected"
                :indeterminate="selectedDays.length > 0 && !allSelected"
                :aria-label="t('payroll.selectAttendanceDates')"
                :disabled="busy || !selectableDates.size"
                @update:model-value="toggleAll(Boolean($event))"
              />
            </th>
            <th scope="col" class="px-3 py-2 text-start font-medium">
              {{ t("attendance.workDate") }}
            </th>
            <th scope="col" class="px-3 py-2 text-start font-medium">
              {{ t("payroll.attendance") }}
            </th>
            <th
              v-for="shift in data.shiftColumns"
              :key="shift.id"
              scope="col"
              class="whitespace-nowrap px-3 py-2 text-start font-medium"
            >
              {{ shift.name }}
            </th>
          </tr>
        </thead>
        <tbody class="divide-y divide-outline-gray-1">
          <tr v-for="row in data.days" :key="row.date">
            <td v-if="allowAdjust" class="w-10 px-3 py-2">
              <Checkbox
                :model-value="selected.includes(row.date)"
                :aria-label="
                  t('payroll.selectAttendanceDate', {
                    date: attendanceDate(row.date),
                  })
                "
                :disabled="busy || !selectableDates.has(row.date)"
                @update:model-value="toggle(row.date, Boolean($event))"
              />
            </td>
            <th
              scope="row"
              class="whitespace-nowrap px-3 py-2 text-start font-normal tabular-nums"
            >
              {{ attendanceDate(row.date) }}
            </th>
            <td class="whitespace-nowrap px-3 py-2">
              <Badge
                :theme="statusTheme[row.day.status]"
                :label="t(`attendance.${row.day.status}`)"
              />
            </td>
            <td
              v-for="shift in data.shiftColumns"
              :key="shift.id"
              class="whitespace-nowrap px-3 py-2"
            >
              <AttendanceShiftCell
                :employee="`${payslip.employeeName} · ${attendanceDate(row.date)}`"
                :shift="shift.name"
                :status="shiftStatus(row.day, shift.id)"
                :editable="editable(row, shift)"
                :disabled="busy"
                :saving="
                  saving &&
                  activeCell?.date === row.date &&
                  activeCell?.shiftId === shift.id
                "
                status-button
                @mark="markShift(row, shift, $event)"
              />
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    <template #footer
      ><Button
        :label="t('common.close')"
        :disabled="saving"
        @click="emit('close')"
    /></template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Badge, Button, Checkbox, LoadingText, Select } from "frappe-ui";
import { useI18n } from "vue-i18n";
import type {
  PayrollPayslip,
  PayrollRun,
} from "../../../../../../shared/employeePayroll";
import ModalPanel from "../../../components/ModalPanel.vue";
import { attendanceDate, statusTheme } from "../composables/useAttendance";
import { shiftStatus } from "../composables/useAttendanceRegister";
import { payrollPeriod } from "../composables/useEmployeePayroll";
import { usePayrollAttendance } from "../composables/usePayrollAttendance";
import AttendanceShiftCell from "./AttendanceShiftCell.vue";

const props = defineProps<{ payslip: PayrollPayslip; run: PayrollRun }>();
const emit = defineEmits<{ close: []; adjusted: [] }>();
const { t } = useI18n();
const {
  data,
  error,
  loading,
  saveError,
  saving,
  allowAdjust,
  busy,
  selected,
  activeCell,
  selectableDates,
  selectedDays,
  allSelected,
  bulkShift,
  bulkMark,
  compatibleShifts,
  shiftOptions,
  markOptions,
  bulkRows,
  toggle,
  toggleAll,
  editable,
  markShift,
  applyBulk,
} = usePayrollAttendance(props, () => emit("adjusted"));
</script>
