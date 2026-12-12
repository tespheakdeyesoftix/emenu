<template>
  <ModalPanel
    :open="true"
    :title="t('employee.detailsTitle')"
    size="large"
    mobile-fullscreen
    :close-on-backdrop="!deleting"
    @close="!deleting && emit('close')"
  >
    <template #header-actions>
      <DetailNavigationButtons
        v-if="!viewOnly"
        :previous-label="t('employee.previousEmployee')"
        :next-label="t('employee.nextEmployee')"
        :can-previous="canPrevious"
        :can-next="canNext"
        :disabled="busy || confirmDelete"
        @previous="emit('previous')"
        @next="emit('next')"
      />
      <Button
        variant="ghost"
        size="lg"
        icon="lucide-refresh-cw"
        class="min-h-10 min-w-10"
        :aria-label="t('pages.orders.refresh')"
        :title="t('pages.orders.refresh')"
        :disabled="busy || confirmDelete"
        @click="reloadDetails"
      />
    </template>

    <div class="space-y-5" :aria-busy="loading || navigationLoading">
      <Alert
        v-if="navigationError"
        theme="amber"
        :title="navigationError"
        role="alert"
      />
      <div v-if="loading" role="status" class="space-y-5 py-2">
        <LoadingText :text="t('common.loading')" />
        <div
          class="h-28 animate-pulse rounded-xl bg-surface-gray-2"
          aria-hidden="true"
        />
        <div
          v-for="index in 3"
          :key="index"
          class="h-20 animate-pulse rounded-xl bg-surface-gray-2"
          aria-hidden="true"
        />
      </div>
      <div v-else-if="error" class="py-8">
        <Alert theme="red" :title="error" />
        <Button class="mt-4" variant="subtle" @click="emit('retry')">{{
          t("common.tryAgain")
        }}</Button>
      </div>
      <template v-else-if="profile">
        <section
          class="rounded-2xl border border-outline-gray-1 bg-surface-gray-1 p-4 sm:p-5"
        >
          <div class="flex min-w-0 items-center gap-3">
            <EmployeeAvatar :employee="profile" large eager />
            <div class="min-w-0 flex-1">
              <div class="flex items-center gap-2">
                <h3
                  class="m-0 min-w-0 break-words text-xl font-semibold text-ink-gray-9"
                >
                  {{ profile.employeeName }}
                </h3>
                <Badge
                  v-if="todayAttendance"
                  class="shrink-0"
                  :theme="statusTheme[todayAttendance.status]"
                  :label="t(`attendance.${todayAttendance.status}`)"
                  :title="attendanceStatusTitle"
                  :aria-label="attendanceStatusTitle"
                />
              </div>
              <div class="mt-2 flex flex-wrap items-center gap-2">
                <Badge
                  :theme="profile.status === 'active' ? 'green' : 'gray'"
                  :label="t(`employee.counts.${profile.status}`)"
                />
                <span class="break-all font-mono text-sm text-ink-gray-5">{{
                  profile.employeeCode
                }}</span>
              </div>
            </div>
          </div>
          <dl
            class="mb-0 mt-5 grid grid-cols-2 gap-4 border-t border-outline-gray-1 pt-4 sm:grid-cols-3"
          >
            <div
              v-for="item in summaryFields"
              :key="item.label"
              class="min-w-0"
            >
              <dt class="text-sm text-ink-gray-5">{{ item.label }}</dt>
              <dd class="m-0 mt-1 break-words text-base-medium text-ink-gray-8">
                {{ item.value || "—" }}
              </dd>
            </div>
          </dl>
          <EmployeeCommissionKpis
            v-if="canViewCommission"
            class="mt-4"
            :data="commission.data.value"
            :loading="commission.loading.value"
            :error="commission.error.value"
          />
        </section>

        <Alert
          v-if="!viewOnly && !profile.canEdit && !client.store.isReadOnly"
          theme="amber"
          :title="t('employee.sharedReadOnly')"
        />
        <SettingsTabs
          v-model="activeTab"
          :tabs="tabs"
          :label="t('employee.detailsTitle')"
        >
          <TabPanel value="profile">
            <div
              class="grid items-start gap-5 lg:grid-cols-[minmax(0,1fr)_18rem]"
            >
              <div class="min-w-0 space-y-5">
                <section class="rounded-xl border border-outline-gray-1 p-4">
                  <h3 class="mb-4 mt-0 text-base-semibold text-ink-gray-9">
                    {{ t("employee.personalDetails") }}
                  </h3>
                  <EmployeeDetailFields :fields="personalFields" />
                </section>
                <section class="rounded-xl border border-outline-gray-1 p-4">
                  <div class="mb-4 flex items-center justify-between gap-3">
                    <h3 class="m-0 text-base-semibold text-ink-gray-9">
                      {{ t("employee.emergencyContacts") }}
                    </h3>
                    <Badge :label="String(profile.emergencyContacts.length)" />
                  </div>
                  <p
                    v-if="!profile.emergencyContacts.length"
                    class="m-0 py-2 text-sm text-ink-gray-5"
                  >
                    {{ t("employee.noContacts") }}
                  </p>
                  <article
                    v-for="(contact, index) in profile.emergencyContacts"
                    :key="index"
                    class="min-w-0 border-b border-outline-gray-1 py-4 first-of-type:pt-0 last:border-0 last:pb-0"
                  >
                    <h4
                      class="mb-3 mt-0 break-words text-base-semibold text-ink-gray-9"
                    >
                      {{ contact.name }}
                    </h4>
                    <EmployeeDetailFields
                      :fields="[
                        {
                          label: t('employee.relationship'),
                          value: contact.relationship,
                        },
                        { label: t('employee.phone'), value: contact.phone },
                        {
                          label: t('employee.alternatePhone'),
                          value: contact.alternatePhone,
                        },
                        { label: t('employee.email'), value: contact.email },
                        {
                          label: t('employee.note'),
                          value: contact.note,
                          wide: true,
                        },
                      ]"
                    />
                  </article>
                </section>
              </div>
              <aside
                class="min-w-0 rounded-xl border border-outline-gray-1 p-4"
              >
                <h3 class="mb-4 mt-0 text-base-semibold text-ink-gray-9">
                  {{ t("employee.employment") }}
                </h3>
                <EmployeeDetailFields
                  :fields="employmentFields"
                  single-column
                />
              </aside>
            </div>
          </TabPanel>
          <TabPanel v-if="canViewSalary" value="salary">
            <EmployeeSalaryPanel
              v-if="activeTab === 'salary'"
              :key="profile.id"
              :employee-id="profile.id"
              :disabled="
                (viewOnly && !allowSalaryEdit) || busy || confirmDelete
              "
              @saved="emit('salary-saved')"
            />
          </TabPanel>
          <TabPanel value="shifts">
            <EmployeeProfileShiftAssignments
              :key="profile.id"
              :profile="profile"
              :preferred-branch-id="attendanceBranchId"
              :disabled="viewOnly || busy || confirmDelete"
            />
          </TabPanel>
        </SettingsTabs>
      </template>
    </div>

    <template #footer>
      <div class="flex w-full flex-wrap items-center justify-between gap-2">
        <Button
          v-if="canManage"
          variant="ghost"
          theme="red"
          size="lg"
          icon-left="lucide-trash-2"
          :label="t('common.delete')"
          :disabled="busy"
          @click="confirmDelete = true"
        />
        <div class="ml-auto flex flex-wrap items-center justify-end gap-2">
          <Button
            v-if="canManage"
            variant="subtle"
            size="lg"
            icon-left="lucide-pencil"
            :label="t('common.edit')"
            :disabled="busy"
            @click="emit('edit')"
          />
          <Button
            variant="solid"
            size="lg"
            :label="t('common.close')"
            :disabled="deleting"
            @click="emit('close')"
          />
        </div>
      </div>
    </template>
  </ModalPanel>

  <ConfirmDialog
    :open="confirmDelete"
    :title="t('employee.deleteTitle')"
    :message="t('employee.deleteMessage', { name: profile?.employeeName })"
    :busy="deleting"
    :error="deleteError"
    @confirm="remove"
    @close="closeConfirmation"
  />
</template>

<script setup lang="ts">
import { Alert, Badge, Button, LoadingText, TabPanel, toast } from "frappe-ui";
import { CalendarClock, UserRound, Wallet } from "lucide-vue-next";
import { computed, onScopeDispose, ref } from "vue";
import { useI18n } from "vue-i18n";
import {
  employeeCommissionKpisEndpoint,
  type EmployeeCommissionKpis as EmployeeCommissionKpiData,
} from "../../../../../../shared/employeeCommissionSummary";
import type { EmployeeTodayAttendance } from "../../../../../../shared/employeeAttendance";
import type {
  EmployeeOptions,
  EmployeeProfile,
  EmployeeSettingCategory,
} from "../../../../../../shared/employees";
import ConfirmDialog from "../../../components/ConfirmDialog.vue";
import DetailNavigationButtons from "../../../components/DetailNavigationButtons.vue";
import ModalPanel from "../../../components/ModalPanel.vue";
import SettingsTabs from "../../../components/SettingsTabs.vue";
import { ControlRequestError } from "../../../stores/admin";
import { formatBusinessDate } from "../../../utils/salesTable";
import EmployeeAvatar from "./EmployeeAvatar.vue";
import EmployeeCommissionKpis from "./EmployeeCommissionKpis.vue";
import EmployeeDetailFields from "./EmployeeDetailFields.vue";
import EmployeeProfileShiftAssignments from "./EmployeeProfileShiftAssignments.vue";
import EmployeeSalaryPanel from "./EmployeeSalaryPanel.vue";
import {
  employeeError,
  useEmployeeClient,
} from "../composables/employeeClient";
import { employeeGender } from "../composables/employeeProfileTabs";
import {
  attendanceDate,
  attendancePath,
  statusTheme,
  useAttendanceQuery,
} from "../composables/useAttendance";

const props = defineProps<{
  profile: EmployeeProfile | null;
  attendanceBranchId?: string;
  options?: EmployeeOptions;
  viewOnly?: boolean;
  allowSalaryEdit?: boolean;
  loading: boolean;
  error: string;
  canPrevious: boolean;
  canNext: boolean;
  navigationLoading: boolean;
  navigationError: string;
}>();
const emit = defineEmits<{
  close: [];
  edit: [];
  deleted: [];
  previous: [];
  next: [];
  retry: [];
  "salary-saved": [];
}>();
const { t, locale } = useI18n();
const activeTab = ref("profile");
const client = useEmployeeClient();
const canViewCommission = computed(() =>
  client.store.canAccessPage("employeeCommissionSummaryReport"),
);
const commission = useAttendanceQuery<EmployeeCommissionKpiData>(() =>
  canViewCommission.value && props.profile
    ? `${employeeCommissionKpisEndpoint}?${new URLSearchParams({ employeeId: props.profile.id })}`
    : "",
);
function reloadDetails() {
  emit("retry");
  void commission.load();
}
const canViewSalary = computed(() => client.store.role === "owner");
const tabs = computed(() => [
  { id: "profile", label: t("employee.profileTab"), icon: UserRound },
  ...(canViewSalary.value
    ? [{ id: "salary", label: t("employee.salary.tab"), icon: Wallet }]
    : []),
  {
    id: "shifts",
    label: t("attendance.employeeShiftAssignmentsTitle"),
    icon: CalendarClock,
  },
]);
const { data: todayAttendance } =
  useAttendanceQuery<EmployeeTodayAttendance | null>(() =>
    props.profile
      ? attendancePath(
          `/${encodeURIComponent(props.profile.id)}/today-attendance`,
          props.attendanceBranchId
            ? { branchId: props.attendanceBranchId }
            : undefined,
        )
      : "",
  );
const attendanceStatusTitle = computed(() => {
  const attendance = todayAttendance.value;
  return attendance
    ? t("attendance.employeeTodayStatus", {
        status: t(`attendance.${attendance.status}`),
        branch: attendance.branch.name,
        date: attendanceDate(attendance.workDate),
      })
    : "";
});
const canManage = computed(
  () => !props.viewOnly && props.profile?.canEdit && !client.store.isReadOnly,
);
const confirmDelete = ref(false);
const deleting = ref(false);
const deleteError = ref("");
const busy = computed(
  () => props.loading || props.navigationLoading || deleting.value,
);
const controller = new AbortController();
const date = (value: string | null) => (value ? formatBusinessDate(value) : "");
const option = (category: EmployeeSettingCategory, id: string | null) =>
  props.options?.settings[category].find((item) => item.id === id)?.name;

const summaryFields = computed(() => {
  const p = props.profile;
  return p
    ? [
        {
          label: t("nav.employeeDepartments"),
          value: option("departments", p.departmentId),
        },
        {
          label: t("nav.employeePositions"),
          value: option("positions", p.positionId),
        },
        { label: t("employee.joinDate"), value: date(p.joinDate) },
      ]
    : [];
});

const personalFields = computed(() => {
  const p = props.profile;
  if (!p) return [];
  const gender = employeeGender(p.gender);
  return [
    { label: t("employee.birthDate"), value: date(p.dateOfBirth) },
    {
      label: t("employee.gender"),
      value: gender ? t(`employee.${gender}`) : p.gender,
    },
    { label: t("employee.phone"), value: p.phoneNumber1 },
    { label: t("employee.alternatePhone"), value: p.phoneNumber2 },
    { label: t("employee.email"), value: p.emailAddress, wide: true },
    { label: t("employee.address"), value: p.address, wide: true },
    { label: t("employee.note"), value: p.note, wide: true },
  ];
});

const employmentFields = computed(() => {
  const p = props.profile;
  if (!p) return [];
  const branches = (props.options?.branches ?? [])
    .filter((branch) => p.branchIds.includes(branch.id))
    .map((branch) => {
      const name = branch.isActive
        ? branch.name
        : t("employee.inactiveBranch", { name: branch.name });
      return branch.id === p.primaryBranchId
        ? t("employee.primaryBranchName", { name })
        : name;
    });
  return [
    { label: t("employee.assignedBranches"), value: branches.join("\n") },
    {
      label: t("employee.allowPayrollGeneration"),
      value: t(
        p.allowPayrollGeneration
          ? "employee.includedInPayroll"
          : "employee.excludedFromPayroll",
      ),
    },
    {
      label: t("nav.employeeEmploymentTypes"),
      value: option("employmentTypes", p.employmentTypeId),
    },
    {
      label: t("employee.reportsTo"),
      value: p.reportsTo && `${p.reportsTo.name} · ${p.reportsTo.code}`,
    },
    ...(p.status === "separated"
      ? [
          {
            label: t("employee.separationDate"),
            value: date(p.separationDate),
          },
          {
            label: t("nav.employeeSeparationReasons"),
            value: option("separationReasons", p.separationReasonId),
          },
          { label: t("employee.separationNote"), value: p.separationNote },
        ]
      : []),
  ];
});

onScopeDispose(() => controller.abort());

function closeConfirmation() {
  confirmDelete.value = false;
  deleteError.value = "";
}

async function remove() {
  const profile = props.profile;
  if (!profile || !canManage.value || busy.value || !confirmDelete.value)
    return;
  deleting.value = true;
  deleteError.value = "";
  try {
    await client.deleteProfile(profile, controller.signal);
    if (!controller.signal.aborted) {
      toast.success(t("employee.deleted"));
      emit("deleted");
    }
  } catch (cause) {
    if (!controller.signal.aborted)
      deleteError.value =
        cause instanceof ControlRequestError &&
        cause.serverCode === "EMPLOYEE_HAS_REPORTS"
          ? t("employee.deleteHasReports")
          : employeeError(cause, t("employee.deleteFailed"), locale.value);
  } finally {
    deleting.value = false;
  }
}
</script>
