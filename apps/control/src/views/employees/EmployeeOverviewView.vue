<template>
  <PageHeader :title="t('nav.employeeOverview')">
    <Button
      variant="ghost"
      size="lg"
      icon="lucide-refresh-cw"
      :aria-label="t('pages.orders.refresh')"
      :title="t('pages.orders.refresh')"
      :loading="refreshing"
      @click="refresh"
    />
    <Button
      v-if="canViewDirectory"
      variant="outline"
      size="lg"
      icon-left="lucide-users"
      :route="controlPages.employees.path"
      :label="t('nav.employees')"
    />
  </PageHeader>

  <div class="space-y-4 pb-6 sm:space-y-5">
    <Alert
      v-if="optionsError"
      theme="red"
      :title="optionsError"
      :primary-action="{ label: t('common.tryAgain'), onClick: loadOptions }"
    />
    <LoadingText
      v-if="optionsLoading && !branches.length"
      class="p-4"
      :text="t('common.loading')"
    />
    <template v-else-if="!optionsError || branches.length">
      <section
        aria-labelledby="employee-workforce-title"
        :aria-busy="workforceLoading"
        class="rounded-2xl border border-teal-100 bg-gradient-to-br from-emerald-50 via-white to-teal-50/70 p-4 sm:p-6"
      >
        <div class="flex flex-wrap items-end justify-between gap-4">
          <div class="flex items-center gap-3">
            <span
              class="grid size-11 shrink-0 place-items-center rounded-xl bg-teal-700 text-white"
            >
              <Users :size="22" aria-hidden="true" />
            </span>
            <div class="min-w-0">
              <h2
                id="employee-workforce-title"
                class="m-0 text-lg font-semibold text-ink-gray-9"
              >
                {{ t("employee.overview.workforce") }}
              </h2>
              <p
                v-if="selectedBranch && branches.length === 1"
                class="mb-0 mt-0.5 break-words text-sm text-ink-gray-6"
              >
                {{ selectedBranch.name }}
              </p>
            </div>
          </div>
          <Select
            v-if="branches.length > 1"
            v-model="branchId"
            :label="t('employee.branch')"
            :options="branchChoices"
            variant="outline"
            size="lg"
            class="w-full sm:w-56"
          />
        </div>

        <Alert
          v-if="workforceError"
          theme="red"
          class="mt-4"
          :title="workforceError"
          :primary-action="{
            label: t('common.tryAgain'),
            onClick: loadWorkforce,
          }"
        />
        <LoadingText
          v-else-if="workforceLoading && !workforce"
          class="mt-5"
          :text="t('common.loading')"
        />
        <dl
          v-else-if="workforce"
          class="mb-0 mt-5 grid grid-cols-2 gap-2.5 sm:grid-cols-4 sm:gap-3"
        >
          <div
            v-for="{ key, icon, palette } in workforceMetrics"
            :key="key"
            class="min-w-0 rounded-xl border border-teal-950/5 bg-white/90 p-3 sm:p-4"
          >
            <dt
              class="flex min-w-0 flex-wrap items-center gap-x-2 gap-y-1 text-xs font-medium text-ink-gray-7 sm:text-sm"
            >
              <span
                class="grid size-7 shrink-0 place-items-center rounded-lg"
                :class="palette"
              >
                <component :is="icon" :size="15" aria-hidden="true" />
              </span>
              {{ t(`employee.counts.${key}`) }}
            </dt>
            <dd
              class="mb-0 ml-0 mt-2 flex flex-wrap items-baseline gap-x-2 gap-y-1 text-2xl font-semibold leading-none tabular-nums text-ink-gray-9 sm:text-3xl"
            >
              {{ n(workforce.counts[key]) }}
              <span
                v-if="key === 'active' && activeRate"
                class="text-xs font-medium text-teal-800"
                :title="
                  t('employee.overview.activeShare', { percent: activeRate })
                "
                >{{ activeRate }}</span
              >
            </dd>
          </div>
        </dl>
      </section>

      <div
        v-if="canViewAttendance || canViewLeave || canViewDirectory"
        class="grid items-start gap-4 sm:gap-5"
        :class="{
          'lg:grid-cols-[minmax(0,1.3fr)_minmax(0,1fr)]':
            canViewAttendance && (canViewLeave || canViewDirectory),
        }"
      >
        <section
          v-if="canViewAttendance"
          class="card min-w-0 rounded-2xl p-4 sm:p-5"
          :aria-busy="attendanceLoading"
        >
          <div class="flex flex-wrap items-start justify-between gap-3">
            <div class="flex min-w-0 items-center gap-3">
              <span
                class="grid size-10 shrink-0 place-items-center rounded-xl bg-teal-50 text-teal-800"
              >
                <CalendarCheck :size="19" aria-hidden="true" />
              </span>
              <div class="min-w-0">
                <h2 class="m-0 text-base font-semibold text-ink-gray-9">
                  {{ t("attendance.homeTitle") }}
                </h2>
                <p class="mb-0 mt-1 text-xs text-ink-gray-6">
                  <time :datetime="attendance?.workDate ?? today">{{
                    attendanceDate(attendance?.workDate ?? today)
                  }}</time>
                  <span class="break-words">
                    ·
                    {{
                      selectedBranch?.name ??
                      t("employee.overview.activeBranches")
                    }}</span
                  >
                </p>
              </div>
            </div>
            <Button
              variant="ghost"
              icon-right="lucide-arrow-right"
              :route="{
                path: controlPages.employeeAttendance.path,
                query: branchId ? { branchId } : {},
              }"
              :label="t('employee.overview.openAttendance')"
              :aria-label="t('attendance.homeOpenRecord')"
            />
          </div>
          <Alert
            v-if="attendanceError"
            theme="red"
            class="mt-4"
            :title="attendanceError"
            :primary-action="{
              label: t('common.tryAgain'),
              onClick: loadAttendance,
            }"
          />
          <LoadingText
            v-else-if="attendanceLoading && !attendance"
            class="mt-4"
            :text="t('common.loading')"
          />
          <template v-else-if="attendance">
            <dl
              v-if="attendance.counts.total"
              class="mb-0 mt-4 grid grid-cols-2 gap-2.5 sm:grid-cols-3"
            >
              <div
                v-for="{ key, palette } in attendanceMetrics"
                :key="key"
                class="rounded-xl p-3"
                :class="palette"
              >
                <dt class="break-words text-xs font-medium sm:text-sm">
                  {{ t(`attendance.${key}`) }}
                </dt>
                <dd
                  class="mb-0 ml-0 mt-2 text-2xl font-semibold leading-none tabular-nums"
                >
                  {{ n(attendance.counts[key]) }}
                </dd>
              </div>
            </dl>
            <p
              v-else
              class="mb-0 mt-4 rounded-xl bg-surface-gray-1 p-3 text-sm text-ink-gray-6"
            >
              {{ t("employee.overview.noAttendance") }}
            </p>
          </template>
        </section>

        <div
          v-if="canViewLeave || canViewDirectory"
          class="grid gap-4 sm:gap-5"
        >
          <section
            v-if="canViewLeave"
            class="card min-w-0 rounded-2xl p-4 sm:p-5"
            :aria-busy="leaveLoading"
          >
            <div class="flex flex-wrap items-start justify-between gap-3">
              <div class="flex min-w-0 items-center gap-3">
                <span
                  class="grid size-10 shrink-0 place-items-center rounded-xl bg-amber-50 text-amber-800"
                >
                  <ClipboardList :size="19" aria-hidden="true" />
                </span>
                <h2 class="m-0 text-base font-semibold text-ink-gray-9">
                  {{ t("employee.overview.pendingLeave") }}
                </h2>
              </div>
              <Button
                variant="ghost"
                icon-right="lucide-arrow-right"
                :route="{
                  path: controlPages.employeeLeaveRequests.path,
                  query: { status: 'pending', branchId: branchId || undefined },
                }"
                :label="t('employee.overview.openLeave')"
              />
            </div>
            <Alert
              v-if="leaveError"
              theme="red"
              class="mt-4"
              :title="leaveError"
              :primary-action="{
                label: t('common.tryAgain'),
                onClick: loadLeave,
              }"
            />
            <LoadingText
              v-else-if="leaveLoading && !leave"
              class="mt-4"
              :text="t('common.loading')"
            />
            <p
              v-else-if="leave"
              class="mb-0 mt-3 text-3xl font-semibold leading-none tabular-nums"
              :class="leave.total ? 'text-amber-800' : 'text-ink-gray-9'"
            >
              {{ n(leave.total) }}
            </p>
          </section>

          <section
            v-if="canViewDirectory"
            class="card min-w-0 rounded-2xl p-4 sm:p-5"
            :aria-busy="joinersLoading"
          >
            <div class="flex flex-wrap items-start justify-between gap-3">
              <div class="flex min-w-0 items-center gap-3">
                <span
                  class="grid size-10 shrink-0 place-items-center rounded-xl bg-sky-50 text-sky-800"
                >
                  <UserRoundPlus :size="19" aria-hidden="true" />
                </span>
                <h2 class="m-0 min-w-0 text-base font-semibold text-ink-gray-9">
                  {{ t("employee.overview.recentJoiners") }}
                </h2>
              </div>
              <Badge v-if="joiners" theme="blue" :label="n(joiners.total)" />
            </div>
            <Alert
              v-if="joinersError"
              theme="red"
              class="mt-4"
              :title="joinersError"
              :primary-action="{
                label: t('common.tryAgain'),
                onClick: loadJoiners,
              }"
            />
            <LoadingText
              v-else-if="joinersLoading && !joiners"
              class="mt-4"
              :text="t('common.loading')"
            />
            <template v-else-if="joiners">
              <ul
                v-if="joiners.employees.length"
                class="mb-0 mt-3 list-none divide-y divide-outline-gray-1 p-0"
              >
                <li
                  v-for="employee in joiners.employees"
                  :key="employee.id"
                  class="flex flex-wrap items-center gap-x-2.5 gap-y-1 py-2.5 last:pb-0"
                >
                  <EmployeeAvatar :employee="employee" />
                  <div class="min-w-0 flex-1">
                    <p
                      class="m-0 break-words text-sm font-medium text-ink-gray-9"
                    >
                      {{ employee.employeeName }}
                    </p>
                    <p class="mb-0 mt-0.5 break-words text-xs text-ink-gray-6">
                      {{ departmentName(employee.departmentId) }}
                    </p>
                  </div>
                  <time
                    v-if="employee.joinDate"
                    :datetime="employee.joinDate"
                    class="shrink-0 text-xs tabular-nums text-ink-gray-6"
                  >
                    {{ attendanceDate(employee.joinDate) }}
                  </time>
                </li>
              </ul>
              <p v-else class="mb-0 mt-3 text-sm text-ink-gray-6">
                {{ t("employee.overview.noRecentJoiners") }}
              </p>
            </template>
          </section>
        </div>
      </div>

      <EmployeePayrollOverview
        v-if="canViewPayroll"
        :data="payrollData"
        :loading="payrollLoading"
        :error="payrollError"
        @retry="loadPayroll"
      />

      <div
        v-if="workforce && !workforceError"
        class="grid gap-4 sm:gap-5"
        :class="{ 'lg:grid-cols-2': showBranches }"
      >
        <EmployeeHeadcountBreakdown
          :icon="Network"
          :title="t('employee.byDepartment')"
          :rows="departmentRows"
        />
        <EmployeeHeadcountBreakdown
          v-if="showBranches"
          :icon="Building2"
          :title="t('employee.byBranch')"
          :description="t('employee.overview.branchCountHelp')"
          :rows="branchRows"
        />
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
import { Alert, Badge, Button, LoadingText, Select } from "frappe-ui";
import {
  Building2,
  CalendarCheck,
  ClipboardList,
  Network,
  UserRoundCheck,
  UserRoundMinus,
  UserRoundPlus,
  UserRoundX,
  Users,
} from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import { controlPages } from "../../../../../shared/controlPages";
import PageHeader from "../../components/PageHeader.vue";
import EmployeeAvatar from "./components/EmployeeAvatar.vue";
import EmployeeHeadcountBreakdown from "./components/EmployeeHeadcountBreakdown.vue";
import EmployeePayrollOverview from "./components/EmployeePayrollOverview.vue";
import { attendanceDate } from "./composables/useAttendance";
import { useEmployeeOverview } from "./composables/useEmployeeOverview";

const { n, t } = useI18n();
const {
  options: { error: optionsError, loading: optionsLoading, load: loadOptions },
  workforce: {
    data: workforce,
    error: workforceError,
    loading: workforceLoading,
    load: loadWorkforce,
  },
  attendance: {
    data: attendance,
    error: attendanceError,
    loading: attendanceLoading,
    load: loadAttendance,
  },
  leave: {
    data: leave,
    error: leaveError,
    loading: leaveLoading,
    load: loadLeave,
  },
  joiners: {
    data: joiners,
    error: joinersError,
    loading: joinersLoading,
    load: loadJoiners,
  },
  payroll: {
    data: payrollData,
    error: payrollError,
    loading: payrollLoading,
    load: loadPayroll,
  },
  branches,
  branchId,
  branchChoices,
  selectedBranch,
  today,
  canViewDirectory,
  canViewAttendance,
  canViewLeave,
  canViewPayroll,
  refreshing,
  refresh,
  showBranches,
  branchRows,
  departmentRows,
  departmentName,
  activeRate,
} = useEmployeeOverview();

const workforceMetrics = [
  { key: "total", icon: Users, palette: "bg-teal-50 text-teal-800" },
  {
    key: "active",
    icon: UserRoundCheck,
    palette: "bg-emerald-50 text-emerald-800",
  },
  {
    key: "inactive",
    icon: UserRoundMinus,
    palette: "bg-amber-50 text-amber-800",
  },
  {
    key: "separated",
    icon: UserRoundX,
    palette: "bg-surface-gray-2 text-ink-gray-7",
  },
] as const;
const attendanceMetrics = [
  { key: "present", palette: "bg-emerald-50 text-emerald-900" },
  { key: "unmarked", palette: "bg-amber-50 text-amber-900" },
  { key: "absent", palette: "bg-rose-50 text-rose-900" },
  { key: "on_leave", palette: "bg-sky-50 text-sky-900" },
  { key: "day_off", palette: "bg-surface-gray-1 text-ink-gray-8" },
  { key: "not_scheduled", palette: "bg-surface-gray-1 text-ink-gray-8" },
] as const;
</script>
