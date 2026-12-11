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
    <PageCreateActions
      v-if="canCreate"
      :actions="[
        { label: t('attendance.addAssignment'), onClick: () => assignmentDialog?.open() },
        {
          label: t('attendance.bulkAssignShifts'),
          icon: 'lucide-list-checks',
          variant: 'subtle',
          onClick: () => assignmentDialog?.openBulk(),
        },
      ]"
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

  <EmployeeShiftAssignmentDialog
    ref="assignmentDialog"
    :options="options"
    :branch-id="branchId"
    @saved="afterSave"
  />
</template>

<script setup lang="ts">
import { Alert, Button, LoadingText, Select, TextInput } from "frappe-ui";
import { CalendarDays, Search } from "lucide-vue-next";
import { computed, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import type {
  AttendanceOptions,
  EmployeeShiftAssignment,
  EmployeeShiftAssignmentPage,
} from "../../../../../shared/employeeAttendance";
import PageHeader from "../../components/PageHeader.vue";
import PageCreateActions from "../../components/PageCreateActions.vue";
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import ResponsiveListView from "../../components/ResponsiveListView.vue";
import { useAdminStore } from "../../stores/admin";
import EmployeeShiftAssignmentDialog from "./components/EmployeeShiftAssignmentDialog.vue";
import {
  attendanceBranchChoices,
  attendanceDate,
  attendancePath,
  useAttendanceQuery,
} from "./composables/useAttendance";
import { shiftAssignmentsPath } from "./composables/useEmployeeShiftAssignments";

const { t } = useI18n();
const store = useAdminStore();
const assignmentDialog =
  ref<InstanceType<typeof EmployeeShiftAssignmentDialog>>();
const {
  data: options,
  loading: optionsLoading,
  error: optionsError,
  load: loadOptions,
} = useAttendanceQuery<AttendanceOptions>(() =>
  attendancePath(`${shiftAssignmentsPath}/options`),
);
const branches = computed(() => attendanceBranchChoices(options.value));
const branchId = ref("");
const search = ref("");
const page = ref(1);
const pageSize = 25;
watch(options, (value) => {
  if (!value?.branches.some((branch) => branch.id === branchId.value))
    branchId.value = store.preferredBranchId(value?.branches ?? []);
});
watch(
  [branchId, search],
  () => {
    page.value = 1;
  },
  { flush: "sync" },
);
const { data, loading, error, load } =
  useAttendanceQuery<EmployeeShiftAssignmentPage>(() =>
    branchId.value
      ? attendancePath(shiftAssignmentsPath, {
          branchId: branchId.value,
          q: search.value,
          page: String(page.value),
          page_size: String(pageSize),
        })
      : "",
  );
const rows = computed(() => data.value?.assignments ?? []);
const total = computed(() => data.value?.total ?? 0);
const canCreate = computed(() => Boolean(assignmentDialog.value?.canCreate));
async function refresh() {
  const currentBranch = branchId.value;
  await loadOptions();
  if (!optionsError.value && branchId.value === currentBranch) await load();
}

function afterSave(target: string) {
  if (branchId.value !== target) branchId.value = target;
  else void load();
}
const rowOptions = {
  selectable: false,
  rowHeight: 64,
  onRowClick: (assignment: EmployeeShiftAssignment) =>
    assignmentDialog.value?.open(assignment),
};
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
