<template>
  <section
    class="rounded-xl border border-outline-gray-1 p-4"
    :aria-busy="loading"
  >
    <div
      v-if="data?.total || (canAssign && assignmentDialog?.canCreate)"
      class="mb-4 flex flex-wrap items-center justify-end gap-2"
    >
      <Badge v-if="data?.total" :label="String(data.total)" />
      <Button
        v-if="canAssign && assignmentDialog?.canCreate"
        variant="subtle"
        icon-left="lucide-plus"
        :label="t('attendance.assignShifts')"
        :disabled="disabled"
        @click="assignmentDialog.open()"
      />
    </div>
    <Alert
      v-if="error"
      theme="red"
      :title="error"
      :primary-action="{ label: t('common.tryAgain'), onClick: load }"
    />
    <LoadingText
      v-else-if="loading"
      :text="t('common.loading')"
      role="status"
    />
    <p
      v-else-if="!data?.assignments.length"
      class="m-0 text-sm text-ink-gray-5"
    >
      {{ t("attendance.noAssignments") }}
    </p>
    <ul v-else class="m-0 grid list-none gap-3 p-0 lg:grid-cols-2">
      <li
        v-for="assignment in data.assignments"
        :key="assignment.id"
        class="min-w-0 rounded-6 border border-outline-gray-1 p-3"
      >
        <p class="m-0 break-words text-sm font-semibold text-ink-gray-9">
          {{ assignment.shiftName }}
        </p>
        <p class="mb-3 mt-1 break-words text-sm text-ink-gray-6">
          {{ assignment.branch.name }}
        </p>
        <EmployeeDetailFields
          :fields="[
            {
              label: t('attendance.assignmentWeekdays'),
              value: assignment.weekdays
                .map((day) => t(`attendance.weekdays.${day}`))
                .join(', '),
            },
            {
              label: t('attendance.effectiveDates'),
              value: `${attendanceDate(assignment.effectiveFrom)} – ${assignment.effectiveTo ? attendanceDate(assignment.effectiveTo) : t('attendance.noEndDate')}`,
            },
          ]"
        />
        <p
          v-if="assignment.retiredOn"
          class="mb-0 mt-2 text-sm text-ink-gray-6"
        >
          {{
            t("attendance.endedFrom", {
              date: attendanceDate(assignment.retiredOn),
            })
          }}
        </p>
      </li>
    </ul>
    <div
      v-if="page > 1 || (data?.total ?? 0) > pageSize"
      class="mt-4 flex flex-wrap justify-end gap-2"
    >
      <Button
        size="sm"
        :label="t('pages.orders.previous')"
        :disabled="page === 1 || loading"
        @click="page--"
      />
      <Button
        size="sm"
        :label="t('pages.orders.next')"
        :disabled="loading || page * pageSize >= (data?.total ?? 0)"
        @click="page++"
      />
    </div>
  </section>
  <EmployeeShiftAssignmentDialog
    v-if="canAssign"
    ref="assignmentDialog"
    :options="options"
    :branch-id="branchId"
    :employee="employee"
    @saved="load"
  />
</template>

<script setup lang="ts">
import { Alert, Badge, Button, LoadingText } from "frappe-ui";
import { computed, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import type {
  AttendanceOptions,
  EmployeeShiftAssignmentPage,
} from "../../../../../../shared/employeeAttendance";
import type { EmployeeProfile } from "../../../../../../shared/employees";
import { useAdminStore } from "../../../stores/admin";
import EmployeeDetailFields from "./EmployeeDetailFields.vue";
import EmployeeShiftAssignmentDialog from "./EmployeeShiftAssignmentDialog.vue";
import {
  attendanceDate,
  attendancePath,
  useAttendanceQuery,
} from "../composables/useAttendance";
import { shiftAssignmentsPath } from "../composables/useEmployeeShiftAssignments";

const props = defineProps<{
  profile: EmployeeProfile;
  preferredBranchId?: string;
  disabled: boolean;
}>();
const { t } = useI18n();
const store = useAdminStore();
const canAssign = computed(
  () =>
    store.canAccessPage("employeeShiftAssignments") &&
    !store.isReadOnly &&
    props.profile.status === "active" &&
    props.profile.branchIds.length > 0,
);
const employee = computed(() => ({
  id: props.profile.id,
  name: props.profile.employeeName,
  code: props.profile.employeeCode,
  branchIds: props.profile.branchIds,
}));
const branchId = computed(() =>
  props.preferredBranchId &&
  employee.value.branchIds.includes(props.preferredBranchId)
    ? props.preferredBranchId
    : (props.profile.primaryBranchId ?? ""),
);
const { data: options } = useAttendanceQuery<AttendanceOptions>(() =>
  canAssign.value ? attendancePath(`${shiftAssignmentsPath}/options`) : "",
);
const assignmentDialog =
  ref<InstanceType<typeof EmployeeShiftAssignmentDialog>>();
const page = ref(1);
const pageSize = 6;
watch(
  () => props.profile.id,
  () => {
    page.value = 1;
  },
  { flush: "sync" },
);
const { data, loading, error, load } =
  useAttendanceQuery<EmployeeShiftAssignmentPage>(() =>
    attendancePath(
      `/${encodeURIComponent(props.profile.id)}/shift-assignments`,
      { page: String(page.value), page_size: String(pageSize) },
    ),
  );
watch(data, (result) => {
  if (result && !result.assignments.length && page.value > 1)
    page.value = Math.max(1, Math.ceil(result.total / pageSize));
});
</script>
