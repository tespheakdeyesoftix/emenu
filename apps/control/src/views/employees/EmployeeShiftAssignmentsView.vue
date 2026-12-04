<template>
  <PageHeader :title="t('nav.employeeShiftAssignments')">
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      variant="subtle"
      size="lg"
      :label="t('pages.orders.refresh')"
      :loading="loading || optionsLoading"
      @click="refresh"
    />
    <ResponsiveActionButton
      v-if="canCreate"
      icon="lucide-plus"
      variant="solid"
      size="lg"
      :label="t('attendance.addAssignment')"
      @click="open()"
    />
    <ResponsiveActionButton
      v-if="canCreate"
      icon="lucide-list-checks"
      variant="subtle"
      size="lg"
      :label="t('attendance.bulkAssignShifts')"
      @click="openBulk"
    />
  </PageHeader>

  <section class="card flex flex-wrap items-end gap-3 p-4 sm:p-5">
    <Select
      v-if="branches.length > 1"
      v-model="branchId"
      :options="branches"
      size="lg"
      variant="outline"
      :label="t('employee.branch')"
      class="w-full sm:w-56"
    />
    <TextInput
      v-model="search"
      type="search"
      size="lg"
      variant="outline"
      class="w-full sm:w-64"
      :aria-label="t('common.search')"
      :placeholder="t('attendance.findEmployee')"
      maxlength="120"
    >
      <template #prefix><Search :size="16" aria-hidden="true" /></template>
    </TextInput>
  </section>

  <section
    class="card mt-5 overflow-hidden"
    :aria-busy="loading || optionsLoading"
  >
    <Alert
      v-if="error || optionsError"
      class="m-4"
      theme="red"
      :title="error || optionsError"
      :primary-action="{ label: t('common.tryAgain'), onClick: refresh }"
    />
    <LoadingText
      v-else-if="loading || optionsLoading"
      class="p-4"
      :text="t('common.loading')"
    />
    <div
      v-else-if="!rows.length"
      class="flex flex-col items-center gap-3 px-6 py-12 text-center text-ink-gray-6"
    >
      <CalendarDays :size="26" aria-hidden="true" />
      <p class="m-0">
        {{ t(branchId ? "attendance.noAssignments" : "attendance.noBranches") }}
      </p>
    </div>
    <ResponsiveListView
      v-else
      card-action
      :columns="columns"
      :rows="rows"
      row-key="id"
      :options="rowOptions"
      class="!w-full p-2"
      style="min-width: 650px"
    >
      <template #cell="{ column, row }">
        <div v-if="column.key === 'employee'" class="min-w-0 text-start">
          <p class="m-0 truncate font-medium" :title="row.employee.name">
            {{ row.employee.name }}
          </p>
          <p class="m-0 truncate font-mono text-xs text-ink-gray-6">
            {{ row.employee.code }}
          </p>
        </div>
        <span
          v-else-if="column.key === 'shiftName'"
          class="block truncate"
          :title="row.shiftName"
          >{{ row.shiftName }}</span
        >
        <span v-else-if="column.key === 'weekdays'" class="text-sm">{{
          row.weekdays.map((day) => t(`attendance.weekdays.${day}`)).join(", ")
        }}</span>
        <div v-else class="text-sm">
          <div>
            {{ attendanceDate(row.effectiveFrom) }} –
            {{
              row.effectiveTo
                ? attendanceDate(row.effectiveTo)
                : t("attendance.noEndDate")
            }}
          </div>
          <div v-if="row.retiredOn" class="text-xs text-ink-gray-6">
            {{
              t("attendance.endedFrom", { date: attendanceDate(row.retiredOn) })
            }}
          </div>
        </div>
      </template>
    </ResponsiveListView>
    <div
      v-if="total"
      class="flex flex-wrap items-center justify-between gap-3 border-t border-outline-gray-1 px-5 py-4"
    >
      <span class="text-sm text-ink-gray-5" aria-live="polite">{{
        t("sales.showing", {
          from: (page - 1) * pageSize + 1,
          to: Math.min(page * pageSize, total),
          total,
        })
      }}</span>
      <div class="flex items-center gap-2">
        <Button
          variant="subtle"
          :disabled="loading || page === 1"
          @click="page--"
          >{{ t("pages.orders.previous") }}</Button
        >
        <Button
          variant="subtle"
          :disabled="loading || page * pageSize >= total"
          @click="page++"
          >{{ t("pages.orders.next") }}</Button
        >
      </div>
    </div>
  </section>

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
    <form
      v-if="draft"
      id="employee-shift-assignment-form"
      class="space-y-4"
      @submit.prevent="submit"
    >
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
        <Select
          v-if="!draft.existing && selectableBranches.length > 1"
          :model-value="draft.branchId"
          :options="selectableBranches"
          :label="t('employee.branch')"
          :disabled="saving"
          @update:model-value="setBranch"
        />
        <div v-if="draft.existing" class="border-b border-outline-gray-1 pb-3">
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
            :has-more="Boolean(peopleData?.hasMore)"
            :loading="peopleLoading"
            :error="peopleError"
            :disabled="saving"
            @toggle="toggleBulkEmployee"
          />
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
            <p v-if="!shiftOptions.length" class="m-0 text-sm text-ink-gray-6">
              {{ t("attendance.noShifts") }}
            </p>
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
        <fieldset
          class="grid grid-cols-3 gap-3 sm:grid-cols-4"
          :disabled="saving || !canEdit"
        >
          <legend class="mb-2 text-sm font-medium">
            {{ t("attendance.assignmentWeekdays") }}
          </legend>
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
        <p v-if="draft.existing?.retiredOn" class="m-0 text-sm text-ink-gray-6">
          {{
            t("attendance.endedFrom", {
              date: attendanceDate(draft.existing.retiredOn),
            })
          }}
        </p>
      </template>
      <Alert v-if="saveError" theme="red" :title="saveError" />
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
          form="employee-shift-assignment-form"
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
import {
  Alert,
  Button,
  Checkbox,
  Combobox,
  LoadingText,
  Select,
  TextInput,
} from "frappe-ui";
import { CalendarDays, Search } from "lucide-vue-next";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import { shiftWeekdays } from "../../../../../shared/employeeAttendance";
import DateFilter from "../../components/DateFilter.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import PageHeader from "../../components/PageHeader.vue";
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import ResponsiveListView from "../../components/ResponsiveListView.vue";
import { attendanceDate } from "./useAttendance";
import ShiftAssignmentEmployeePicker from "./ShiftAssignmentEmployeePicker.vue";
import { useEmployeeShiftAssignments } from "./useEmployeeShiftAssignments";

const { t } = useI18n();
const {
  options,
  branches,
  branchId,
  today,
  search,
  page,
  pageSize,
  rows,
  total,
  directory,
  draft,
  ending,
  bulk,
  selectedEmployees,
  employeeQuery,
  peoplePage,
  selectableBranches,
  shiftOptions,
  people,
  employeeOptions,
  canCreate,
  canEdit,
  canSubmit,
  canEnd,
  saving,
  saveError,
  open,
  openBulk,
  setBranch,
  pickEmployee,
  toggleBulkEmployee,
  close,
  submit,
} = useEmployeeShiftAssignments();
const { loading, error, load } = directory;
const { loading: optionsLoading, error: optionsError } = options;
const {
  data: peopleData,
  loading: peopleLoading,
  error: peopleError,
  load: loadPeople,
} = people;
const refresh = () => (optionsError.value ? options.load() : load());
const rowOptions = { selectable: false, rowHeight: 64, onRowClick: open };
const columns = computed(() => [
  { key: "employee", label: t("employee.name"), width: "minmax(160px, 1fr)" },
  {
    key: "shiftName",
    label: t("attendance.shift"),
    width: "minmax(126px, 1fr)",
  },
  {
    key: "weekdays",
    label: t("attendance.assignmentWeekdays"),
    width: "minmax(150px, 1fr)",
  },
  {
    key: "effectiveFrom",
    label: t("attendance.effectiveDates"),
    width: "minmax(185px, 1fr)",
  },
]);
</script>
