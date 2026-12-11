<template>
  <PageHeader :title="t('nav.employeeLeaveRequests')">
    <PageCreateActions
      v-if="!store.isReadOnly && activeBranches.length"
      :actions="[{ label: t('attendance.requestLeave'), size: 'md', onClick: openNew }]"
    />
  </PageHeader>
  <div
    class="mb-4 grid items-end gap-3 sm:grid-cols-2"
    :class="{ 'lg:grid-cols-3': showBranchFilter }"
  >
    <TextInput
      v-model="search"
      type="search"
      :label="t('attendance.findEmployee')"
    />
    <Select
      v-model="status"
      :label="t('employee.status')"
      :options="statusOptions"
    />
    <Select
      v-if="showBranchFilter"
      v-model="filterBranchId"
      :label="t('employee.branch')"
      :options="filterBranchOptions"
    />
  </div>
  <section class="card overflow-hidden" :aria-busy="loading || optionsLoading">
    <Alert
      v-if="optionsError || error"
      class="m-4"
      theme="red"
      :title="optionsError || error"
      :primary-action="{
        label: t('common.tryAgain'),
        onClick: optionsError ? loadOptions : load,
      }"
    />
    <LoadingText
      v-else-if="loading || optionsLoading"
      class="p-4"
      :text="t('common.loading')"
    />
    <p
      v-else-if="!data?.requests.length"
      class="m-0 p-4 text-sm text-ink-gray-6"
    >
      {{ t("attendance.noLeave") }}
    </p>
    <ul v-else class="m-0 list-none divide-y divide-outline-gray-2 p-0">
      <li
        v-for="item in data.requests"
        :key="item.id"
        class="flex flex-wrap items-center gap-3 p-4"
      >
        <div class="min-w-0 basis-48 flex-1">
          <div class="font-medium">{{ item.employee.name }}</div>
          <div class="text-sm text-ink-gray-6">
            {{ dateRange(item) }} ·
            {{ item.shiftName ?? t("attendance.full_day") }}
          </div>
          <div class="text-sm text-ink-gray-6">
            {{ item.branches.map((branch) => branch.name).join(", ") }}
          </div>
        </div>
        <Badge
          :theme="themes[item.status]"
          :label="t(`attendance.${item.status}`)"
        />
        <Button
          :label="t('attendance.details')"
          icon-left="lucide-eye"
          @click="openDetail(item)"
        />
      </li>
    </ul>
    <div
      v-if="data && (page > 1 || data.total > pageSize)"
      class="flex justify-end gap-2 border-t border-outline-gray-2 p-3"
    >
      <Button
        :label="t('attendance.previous')"
        :disabled="page === 1 || loading"
        @click="page--"
      />
      <Button
        :label="t('attendance.next')"
        :disabled="page * pageSize >= data.total || loading"
        @click="page++"
      />
    </div>
  </section>

  <ModalPanel
    :open="Boolean(draft)"
    :title="t('attendance.requestLeave')"
    :close-on-backdrop="!saving"
    @close="!saving && (draft = null)"
  >
    <form
      v-if="draft"
      id="employee-leave-form"
      class="space-y-4"
      @submit.prevent="submit"
    >
      <Select
        v-model="draft.scope"
        :options="scopeOptions"
        :label="t('attendance.leaveScope')"
      />
      <Select
        v-if="draft.scope === 'shift' && activeBranches.length > 1"
        v-model="draft.branchId"
        :options="activeBranches"
        :label="t('employee.branch')"
      />
      <Combobox
        v-model:query="employeeQuery"
        :model-value="draft.employeeId"
        :options="peopleOptions"
        :label="t('employee.name')"
        :filter="false"
        :loading="peopleLoading"
        @update:model-value="
          pickEmployee(typeof $event === 'string' ? $event : '')
        "
      />
      <Alert
        v-if="peopleError"
        theme="red"
        :title="peopleError"
        :primary-action="{ label: t('common.tryAgain'), onClick: loadPeople }"
      />
      <div class="grid gap-3 sm:grid-cols-2">
        <DateFilter
          v-model="draft.fromDate"
          :label="
            t(
              draft.scope === 'shift'
                ? 'attendance.workDate'
                : 'attendance.fromDate',
            )
          "
        />
        <DateFilter
          v-if="draft.scope === 'full_day'"
          v-model="draft.toDate"
          :label="t('attendance.toDate')"
        />
        <Select
          v-else
          v-model="draft.shiftId"
          :label="t('attendance.shift')"
          :options="shiftOptions"
        />
      </div>
      <Select
        v-if="leaveTypes.length > 1"
        v-model="draft.leaveTypeId"
        :options="leaveTypes"
        :label="t('attendance.leaveType')"
      />
      <Textarea
        v-model="draft.reason"
        :label="t('attendance.reason')"
        maxlength="500"
      />
      <Alert v-if="saveError" theme="red" :title="saveError" />
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button
          :label="t('common.cancel')"
          :disabled="saving"
          @click="draft = null"
        />
        <Button
          form="employee-leave-form"
          type="submit"
          variant="solid"
          :label="t('attendance.submitRequest')"
          :loading="saving"
          :disabled="!canSubmit"
        />
      </div>
    </template>
  </ModalPanel>

  <ModalPanel
    :open="Boolean(detail)"
    :title="t('attendance.details')"
    :close-on-backdrop="!saving"
    @close="!saving && (detail = null)"
  >
    <div v-if="detail" class="space-y-4">
      <div class="flex items-center justify-between gap-2">
        <div>
          <div class="font-medium">{{ detail.employee.name }}</div>
          <div class="text-sm text-ink-gray-6">{{ detail.employee.code }}</div>
        </div>
        <Badge
          :theme="themes[detail.status]"
          :label="t(`attendance.${detail.status}`)"
        />
      </div>
      <dl class="m-0 grid gap-3 sm:grid-cols-2">
        <div>
          <dt>{{ t("attendance.leaveScope") }}</dt>
          <dd class="m-0 text-sm text-ink-gray-6">
            {{ detail.shiftName ?? t("attendance.full_day") }}
          </dd>
        </div>
        <div>
          <dt>{{ t("attendance.workDate") }}</dt>
          <dd class="m-0 text-sm text-ink-gray-6">{{ dateRange(detail) }}</dd>
        </div>
        <div>
          <dt>{{ t("employee.assignedBranches") }}</dt>
          <dd class="m-0 text-sm text-ink-gray-6">
            {{ detail.branches.map((branch) => branch.name).join(", ") }}
          </dd>
        </div>
        <div v-if="detail.leaveTypeId">
          <dt>{{ t("attendance.leaveType") }}</dt>
          <dd class="m-0 text-sm text-ink-gray-6">
            {{ typeName(detail.leaveTypeId) }}
          </dd>
        </div>
        <div v-if="detail.reason" class="sm:col-span-2">
          <dt>{{ t("attendance.reason") }}</dt>
          <dd class="m-0 whitespace-pre-wrap text-sm text-ink-gray-6">
            {{ detail.reason }}
          </dd>
        </div>
        <div v-if="detail.reviewedAt">
          <dt>{{ t("attendance.reviewedAt") }}</dt>
          <dd class="m-0 text-sm text-ink-gray-6">
            {{ attendanceTime(detail.reviewedAt, timezone) }}
          </dd>
        </div>
        <div v-if="detail.reviewNote">
          <dt>{{ t("attendance.decisionNote") }}</dt>
          <dd class="m-0 whitespace-pre-wrap text-sm text-ink-gray-6">
            {{ detail.reviewNote }}
          </dd>
        </div>
        <div v-if="detail.cancelledAt">
          <dt>{{ t("attendance.cancelledAt") }}</dt>
          <dd class="m-0 text-sm text-ink-gray-6">
            {{ attendanceTime(detail.cancelledAt, timezone) }}
          </dd>
        </div>
        <div v-if="detail.cancellationNote">
          <dt>{{ t("attendance.cancellationNote") }}</dt>
          <dd class="m-0 whitespace-pre-wrap text-sm text-ink-gray-6">
            {{ detail.cancellationNote }}
          </dd>
        </div>
      </dl>
      <Textarea
        v-if="canDecide"
        v-model="decisionNote"
        :label="t('attendance.decisionNote')"
        maxlength="500"
        :disabled="saving"
      />
      <Alert v-if="saveError" theme="red" :title="saveError" />
    </div>
    <template #footer>
      <div class="flex flex-wrap justify-end gap-2">
        <Button
          :label="t('attendance.close')"
          :disabled="saving"
          @click="detail = null"
        />
        <Button
          v-if="canDecide"
          :label="t('attendance.cancelRequest')"
          :disabled="saving"
          @click="decide('cancelled')"
        />
        <template v-if="canDecide && detail?.status === 'pending'">
          <Button
            :label="t('attendance.reject')"
            theme="red"
            :disabled="saving"
            @click="decide('rejected')"
          />
          <Button
            :label="t('attendance.approve')"
            variant="solid"
            :loading="saving"
            @click="decide('approved')"
          />
        </template>
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import Combobox from "../../components/DebouncedCombobox.vue";
import { Alert, Badge, Button, LoadingText, Select, Textarea, TextInput } from "frappe-ui";
import { useI18n } from "vue-i18n";
import DateFilter from "../../components/DateFilter.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import PageHeader from "../../components/PageHeader.vue";
import PageCreateActions from "../../components/PageCreateActions.vue";
import { attendanceTime } from "./composables/useAttendance";
import { useLeaveRequests } from "./composables/useLeaveRequests";

const { t } = useI18n();
const themes = {
  pending: "amber",
  approved: "green",
  rejected: "red",
  cancelled: "gray",
} as const;
const {
  store,
  activeBranches,
  openNew,
  search,
  status,
  statusOptions,
  filterBranchId,
  filterBranchOptions,
  showBranchFilter,
  loading,
  optionsLoading,
  optionsError,
  error,
  loadOptions,
  load,
  data,
  dateRange,
  openDetail,
  page,
  pageSize,
  draft,
  saving,
  scopeOptions,
  peopleOptions,
  employeeQuery,
  peopleLoading,
  peopleError,
  loadPeople,
  pickEmployee,
  shiftOptions,
  leaveTypes,
  saveError,
  canSubmit,
  submit,
  detail,
  typeName,
  timezone,
  decisionNote,
  canDecide,
  decide,
} = useLeaveRequests();
</script>
