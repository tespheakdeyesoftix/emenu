<template>
  <ModalPanel
    :open="Boolean(draft)"
    :title="
      t(
        ending
          ? 'attendance.endAssignment'
          : draft?.existing
            ? canEdit
              ? 'attendance.editAssignment'
              : 'attendance.assignmentDetails'
            : bulk
              ? 'attendance.bulkAssignShifts'
              : 'attendance.addAssignment',
      )
    "
    :size="bulk ? 'large' : 'default'"
    :close-on-backdrop="!saving"
    @close="close"
  >
    <form v-if="draft" :id="formId" class="space-y-4" @submit.prevent="submit">
      <template v-if="ending">
        <p class="m-0 text-sm">
          {{
            t("attendance.endAssignmentConfirm", {
              date: attendanceDate(today),
            })
          }}
        </p>
      </template>
      <template v-else>
        <div v-if="branchWithoutShifts" class="space-y-2">
          <Alert
            theme="amber"
            :title="
              t('attendance.assignmentNoActiveShifts', {
                branch: branchWithoutShifts.name,
              })
            "
            :description="
              shiftOptions.length
                ? t('attendance.assignmentUsingBranch', {
                    branch: selectedBranch?.name,
                  })
                : t('attendance.assignmentEnableShift')
            "
          />
          <Button
            v-if="store.canAccessPage('employeeShiftSettings')"
            type="button"
            variant="outline"
            :label="t('nav.employeeShiftSettings')"
            :route="{
              name: 'employeeShiftSettings',
              query: { branchId: branchWithoutShifts.id },
            }"
            :disabled="saving"
          />
        </div>
        <template v-if="draft.existing || shiftOptions.length">
          <Select
            v-if="!draft.existing && selectableBranches.length > 1"
            :model-value="draft.branchId"
            :options="selectableBranches"
            :label="t('employee.branch')"
            :disabled="saving"
            @update:model-value="setBranch"
          />
          <div
            v-if="draft.existing"
            class="border-b border-outline-gray-1 pb-3"
          >
            <p class="m-0 font-medium">{{ draft.existing.employee.name }}</p>
            <p class="m-0 mt-1 text-sm text-ink-gray-6">
              {{ draft.existing.shiftName }}
            </p>
          </div>
          <template v-else>
            <ShiftAssignmentEmployeePicker
              v-if="bulk"
              v-model:query="employeeQuery"
              v-model:page="peoplePage"
              :people="peopleData?.employees ?? []"
              :selected="selectedEmployees"
              :all-employees="allEmployees"
              :excluded-ids="excludedEmployeeIds"
              :has-more="Boolean(peopleData?.hasMore)"
              :loading="peopleLoading"
              :error="peopleError"
              :disabled="saving"
              @toggle="toggleBulkEmployee"
              @select-all="selectAllEmployees"
            />
            <div
              v-else-if="employee"
              class="border-b border-outline-gray-1 pb-3"
            >
              <p class="m-0 font-medium">{{ employee.name }}</p>
              <p class="m-0 mt-1 text-sm text-ink-gray-6">
                {{ employee.code }}
              </p>
            </div>
            <Combobox
              v-else
              v-model:query="employeeQuery"
              :model-value="draft.employeeId"
              :options="employeeOptions"
              :filter="false"
              :loading="peopleLoading"
              :label="t('employee.name')"
              :disabled="saving"
              @update:model-value="pickEmployee"
            />
            <Alert
              v-if="peopleError"
              theme="red"
              :title="peopleError"
              :primary-action="{
                label: t('common.tryAgain'),
                onClick: loadPeople,
              }"
            />
            <fieldset class="space-y-2" :disabled="saving">
              <legend class="mb-2 text-sm font-medium">
                {{ t("attendance.shifts") }}
              </legend>
              <Checkbox
                v-for="shift in shiftOptions"
                :key="shift.id"
                :model-value="draft.shiftIds.includes(shift.id)"
                :label="shift.name"
                @update:model-value="
                  draft.shiftIds = $event
                    ? [...draft.shiftIds, shift.id]
                    : draft.shiftIds.filter((id) => id !== shift.id)
                "
              />
            </fieldset>
          </template>
          <fieldset :disabled="saving || !canEdit">
            <legend class="mb-2 text-sm font-medium">
              {{ t("attendance.assignmentWeekdays") }}
            </legend>
            <Button
              v-if="canEdit"
              type="button"
              size="sm"
              variant="outline"
              class="mb-2"
              :disabled="saving"
              :label="
                t(
                  draft.weekdays.length === shiftWeekdays.length
                    ? 'attendance.clearWeekdays'
                    : 'attendance.selectAllWeekdays',
                )
              "
              @click="
                draft.weekdays =
                  draft.weekdays.length === shiftWeekdays.length
                    ? []
                    : [...shiftWeekdays]
              "
            />
            <div class="grid grid-cols-3 gap-3 sm:grid-cols-4">
              <Checkbox
                v-for="day in shiftWeekdays"
                :key="day"
                :model-value="draft.weekdays.includes(day)"
                :label="t(`attendance.weekdays.${day}`)"
                :disabled="saving || !canEdit"
                @update:model-value="
                  draft.weekdays = $event
                    ? [...draft.weekdays, day]
                    : draft.weekdays.filter((value) => value !== day)
                "
              />
            </div>
          </fieldset>
          <div class="grid gap-3 sm:grid-cols-2">
            <DateFilter
              v-model="draft.effectiveFrom"
              :label="t('attendance.effectiveFrom')"
              :disabled="saving || !canEdit"
            />
            <DateFilter
              v-model="draft.effectiveTo"
              :label="t('attendance.effectiveTo')"
              :disabled="saving || !canEdit"
            />
          </div>
          <p
            v-if="draft.existing?.retiredOn"
            class="m-0 text-sm text-ink-gray-6"
          >
            {{
              t("attendance.endedFrom", {
                date: attendanceDate(draft.existing.retiredOn),
              })
            }}
          </p>
          <p
            v-if="submitHint && !saveError"
            class="m-0 text-sm text-ink-gray-6"
            role="status"
          >
            {{ submitHint }}
          </p>
        </template>
      </template>
      <Alert v-if="saveError" theme="red" :title="saveError" />
      <Alert
        v-else-if="bulkNotice"
        theme="amber"
        :title="bulkNotice"
        role="status"
      />
    </form>
    <template #footer>
      <div class="flex flex-wrap justify-end gap-2">
        <Button
          v-if="canEnd && !ending"
          theme="red"
          variant="ghost"
          class="me-auto"
          :label="t('attendance.endAssignment')"
          :disabled="saving"
          @click="
            ending = true;
            saveError = '';
          "
        />
        <Button
          :label="t(ending ? 'common.cancel' : 'attendance.close')"
          :disabled="saving"
          @click="ending ? (ending = false) : close()"
        />
        <Button
          v-if="canEdit"
          :form="formId"
          type="submit"
          variant="solid"
          :theme="ending ? 'red' : 'gray'"
          :label="t(ending ? 'attendance.endAssignment' : 'common.save')"
          :loading="saving"
          :disabled="ending ? !canEnd : !canSubmit"
        />
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import Combobox from "../../../components/DebouncedCombobox.vue";
import { Alert, Button, Checkbox, Select } from "frappe-ui";
import { useId } from "vue";
import { useI18n } from "vue-i18n";
import {
  shiftWeekdays,
  type AttendanceOptions,
} from "../../../../../../shared/employeeAttendance";
import type { EmployeeReference } from "../../../../../../shared/employees";
import DateFilter from "../../../components/DateFilter.vue";
import ModalPanel from "../../../components/ModalPanel.vue";
import ShiftAssignmentEmployeePicker from "./ShiftAssignmentEmployeePicker.vue";
import { attendanceDate } from "../composables/useAttendance";
import { useEmployeeShiftAssignments } from "../composables/useEmployeeShiftAssignments";

const props = defineProps<{
  options?: AttendanceOptions;
  branchId: string;
  employee?: EmployeeReference & { branchIds: string[] };
}>();
const emit = defineEmits<{ saved: [branchId: string] }>();
const { t } = useI18n();
const formId = `employee-shift-assignment-${useId()}`;
const {
  store,
  today,
  draft,
  ending,
  bulk,
  allEmployees,
  selectedEmployees,
  excludedEmployeeIds,
  bulkNotice,
  employeeQuery,
  peoplePage,
  selectableBranches,
  selectedBranch,
  branchWithoutShifts,
  shiftOptions,
  people,
  employeeOptions,
  canCreate,
  canEdit,
  canSubmit,
  submitHint,
  canEnd,
  saving,
  saveError,
  open,
  openBulk,
  setBranch,
  pickEmployee,
  selectAllEmployees,
  toggleBulkEmployee,
  close,
  submit,
} = useEmployeeShiftAssignments({
  options: () => props.options,
  branchId: () => props.branchId,
  employee: () => props.employee,
  onSaved: (branchId) => emit("saved", branchId),
});

const {
  data: peopleData,
  loading: peopleLoading,
  error: peopleError,
  load: loadPeople,
} = people;

defineExpose({ canCreate, open, openBulk });
</script>
