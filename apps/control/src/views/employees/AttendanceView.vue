<template>
  <PageHeader :title="t('nav.employeeAttendance')">
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      :label="t('pages.orders.refresh')"
      variant="subtle"
      size="lg"
      :loading="loading || optionsLoading"
      @click="refresh"
    />
  </PageHeader>

  <section
    class="attendance-filter-card card p-4 sm:p-5"
    :aria-label="t('attendance.filters')"
  >
    <div class="flex min-w-0 flex-nowrap items-center gap-2.5">
      <div class="min-w-0 max-w-[14rem] flex-1">
        <TextInput
          v-model="search"
          type="search"
          size="lg"
          variant="outline"
          class="w-full min-w-0"
          :aria-label="t('common.search')"
          :placeholder="t('attendance.findEmployee')"
          :maxlength="120"
        >
          <template #prefix><Search :size="16" aria-hidden="true" /></template>
        </TextInput>
      </div>
      <div class="attendance-inline-filters flex shrink-0 items-center gap-2.5">
        <AttendanceFilterFields
          v-model="filters"
          :today="today"
          :branches="branches"
          :status-options="statusOptions"
        />
      </div>
      <div class="ml-auto flex shrink-0 items-center gap-2.5">
        <Button
          id="attendance-advanced-filters"
          variant="subtle"
          size="lg"
          :aria-label="t('sales.advancedFilters')"
          :title="t('sales.advancedFilters')"
          aria-haspopup="dialog"
          :aria-expanded="advancedOpen"
          :aria-controls="
            advancedOpen ? 'attendance-filter-options' : undefined
          "
          :disabled="!today"
          @click="openAdvanced"
        >
          <template #prefix
            ><SlidersHorizontal :size="16" aria-hidden="true"
          /></template>
          <span class="attendance-filter-action-label">{{
            t("sales.advancedFilters")
          }}</span>
          <Badge
            v-if="activeFilterCount"
            :label="String(activeFilterCount)"
            theme="blue"
          />
        </Button>
        <Button
          variant="ghost"
          size="lg"
          :disabled="!hasFilters"
          :aria-label="t('pages.orders.clearFilters')"
          :title="t('pages.orders.clearFilters')"
          @click="clearFilters"
        >
          <template #prefix
            ><RotateCcw :size="15" aria-hidden="true"
          /></template>
          <span class="attendance-filter-action-label">{{
            t("pages.orders.clearFilters")
          }}</span>
        </Button>
      </div>
    </div>
    <div
      v-if="filters.workDate"
      class="attendance-compact-context mt-3 flex flex-wrap items-center gap-2 text-sm text-ink-gray-6"
    >
      <span>{{ attendanceDate(filters.workDate) }}</span>
      <span v-if="branches.length > 1">· {{ branchName }}</span>
      <Badge
        v-if="filters.status"
        :label="t(`attendance.${filters.status}`)"
        theme="blue"
      />
    </div>
    <div
      v-if="optionsError"
      class="mt-3 flex flex-wrap items-center gap-2 text-sm text-ink-red-4"
      role="alert"
    >
      <span>{{ optionsError }}</span>
      <Button variant="ghost" :loading="optionsLoading" @click="loadOptions">{{
        t("common.tryAgain")
      }}</Button>
    </div>
  </section>

  <section
    v-if="counts"
    class="mt-5 grid grid-cols-2 gap-3 sm:grid-cols-4 xl:grid-cols-7"
    :aria-label="t('attendance.summary')"
  >
    <article
      v-for="key in countKeys"
      :key="key"
      class="card min-w-0 p-3 sm:p-4"
    >
      <p class="m-0 text-sm text-ink-gray-6">
        {{ t(key === "total" ? "employee.counts.total" : `attendance.${key}`) }}
      </p>
      <p class="mb-0 mt-2 text-2xl font-semibold tabular-nums text-ink-gray-9">
        {{ counts[key] }}
      </p>
    </article>
  </section>

  <section
    class="card mt-5 overflow-hidden"
    :aria-busy="loading || optionsLoading"
  >
    <LoadingText
      v-if="optionsLoading || loading"
      role="status"
      class="sr-only"
      :text="t('common.loading')"
    />
    <div v-if="error" class="p-5">
      <Alert theme="red" :title="error" />
      <Button variant="subtle" class="mt-3" @click="load">{{
        t("common.tryAgain")
      }}</Button>
    </div>
    <div
      v-else-if="(optionsLoading || loading) && !rows.length"
      class="space-y-4 p-5"
      aria-hidden="true"
    >
      <div
        v-for="row in 6"
        :key="row"
        class="h-12 animate-pulse rounded-lg bg-surface-gray-2"
      />
    </div>
    <div
      v-else-if="!rows.length && !optionsError"
      class="flex flex-col items-center px-6 py-16 text-center"
    >
      <div class="mb-4 rounded-2xl bg-surface-gray-2 p-4 text-ink-gray-5">
        <CalendarClock :size="26" aria-hidden="true" />
      </div>
      <h3 class="m-0 text-lg font-semibold text-ink-gray-9">
        {{
          t(
            !filters.branchId
              ? "attendance.noBranches"
              : hasFilters
                ? "attendance.noMatches"
                : "attendance.noAttendance",
          )
        }}
      </h3>
      <Button
        v-if="hasFilters"
        variant="subtle"
        class="mt-5"
        @click="clearFilters"
        >{{ t("pages.orders.clearFilters") }}</Button
      >
    </div>
    <div v-else-if="rows.length" :class="{ 'opacity-60': loading }">
      <div
        v-if="!store.isReadOnly && (canSelect || selected.length)"
        class="flex flex-wrap items-center gap-3 border-b border-outline-gray-1 px-5 py-3"
      >
        <Checkbox
          :model-value="allSelected"
          :label="t('attendance.selectAll')"
          :disabled="!canSelect || saving"
          @update:model-value="selectAll(Boolean($event))"
        />
        <span
          v-if="selected.length"
          class="text-sm text-ink-gray-6"
          aria-live="polite"
          >{{ t("attendance.selected", { count: selected.length }) }}</span
        >
        <Button
          v-if="selected.length"
          class="ml-auto"
          variant="solid"
          icon-left="lucide-list-checks"
          :label="t('attendance.assignAttendance')"
          :disabled="!canSelect || saving"
          @click="openBulk"
        />
      </div>
      <Alert
        v-if="saveError && !bulkOpen"
        theme="red"
        :title="saveError"
        class="m-3"
      />
      <p
        v-if="!shiftColumns.length"
        class="m-0 px-5 py-3 text-sm text-ink-gray-6"
      >
        {{ t("attendance.noShifts") }}
      </p>
      <div
        class="overflow-x-auto"
        tabindex="0"
        role="region"
        :aria-label="t('nav.employeeAttendance')"
      >
        <table class="w-full border-separate border-spacing-0 text-start">
          <thead class="text-sm text-ink-gray-7">
            <tr>
              <th
                scope="col"
                class="sticky start-0 z-10 min-w-52 border-b border-e border-outline-gray-1 bg-surface-gray-2 px-3 py-3 text-start font-semibold sm:min-w-60 sm:px-5"
              >
                {{ t("employee.name") }}
              </th>
              <th
                v-for="column in shiftColumns"
                :key="column.id"
                scope="col"
                class="min-w-32 border-b border-outline-gray-1 bg-surface-gray-2 px-3 py-3 text-start font-semibold sm:min-w-40"
              >
                {{ column.name }}
              </th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="row in rows" :key="row.id">
              <th
                scope="row"
                class="sticky start-0 z-10 max-w-52 border-b border-e border-outline-gray-1 bg-surface-base px-3 py-2 text-start font-normal sm:max-w-64 sm:px-5"
              >
                <div class="flex items-center gap-2">
                  <Checkbox
                    v-if="!store.isReadOnly"
                    :model-value="selected.includes(row.id)"
                    :aria-label="
                      t('attendance.selectEmployee', {
                        name: row.employee.name,
                      })
                    "
                    :disabled="
                      !selectable.includes(row.id) || !canSelect || saving
                    "
                    @update:model-value="toggle(row.id, Boolean($event))"
                  />
                  <EmployeeAvatar :employee="row.avatar" />
                  <div class="min-w-0 flex-1">
                    <div class="flex min-w-0 items-center gap-1.5">
                      <Button
                        variant="ghost"
                        class="!h-auto min-w-0 !justify-start !px-0 text-start"
                        :label="row.employee.name"
                        :title="row.employee.name"
                        :disabled="loading || saving"
                        @click="day = row"
                      />
                      <Badge
                        class="shrink-0"
                        size="sm"
                        :theme="statusTheme[row.status]"
                        :label="t(`attendance.${row.status}`)"
                      />
                    </div>
                    <p class="m-0 truncate font-mono text-xs text-ink-gray-6">
                      {{ row.employee.code }}
                    </p>
                  </div>
                </div>
              </th>
              <td
                v-for="column in shiftColumns"
                :key="column.id"
                class="border-b border-outline-gray-1 px-3 py-2 align-middle"
              >
                <AttendanceShiftCell
                  :employee="row.employee.name"
                  :shift="column.name"
                  :status="shiftStatus(row, column.id)"
                  :editable="canMarkShift(row, column)"
                  :disabled="loading || saving"
                  :saving="
                    activeCell?.employeeId === row.id &&
                    activeCell?.shiftId === column.id &&
                    saving
                  "
                  @mark="markShift(row, column, $event)"
                />
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </div>
    <div
      v-if="total && !error"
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
        <span class="px-2 text-sm text-ink-gray-6">{{
          t("pages.orders.page", { page })
        }}</span>
        <Button
          variant="subtle"
          :disabled="loading || page * pageSize >= total"
          @click="page++"
          >{{ t("pages.orders.next") }}</Button
        >
      </div>
    </div>
  </section>

  <BottomSheet
    v-if="isMobile"
    v-model:open="advancedOpen"
    :title="t('sales.advancedFilters')"
    @after-leave="restoreFilterFocus"
  >
    <form
      id="attendance-filter-options"
      data-no-sheet-drag
      @submit.prevent="applyAdvanced"
    >
      <div class="grid gap-4 px-5 pb-5 pt-2">
        <AttendanceFilterFields
          v-model="advancedDraft"
          :today="today"
          :branches="branches"
          :status-options="statusOptions"
          labeled
          in-sheet
        />
      </div>
      <div
        class="sticky bottom-0 grid grid-cols-2 gap-2 border-t border-outline-gray-1 bg-surface-base px-5 pt-4 pb-[max(1rem,env(safe-area-inset-bottom))]"
      >
        <Button
          type="button"
          variant="subtle"
          size="lg"
          @click="closeAdvanced"
          >{{ t("common.cancel") }}</Button
        >
        <Button type="submit" variant="solid" size="lg">{{
          t("pages.reports.apply")
        }}</Button>
      </div>
    </form>
  </BottomSheet>
  <ModalPanel
    v-else
    :open="advancedOpen"
    :title="t('sales.advancedFilters')"
    @close="closeAdvanced"
  >
    <div id="attendance-filter-options" class="grid gap-4">
      <AttendanceFilterFields
        v-model="advancedDraft"
        :today="today"
        :branches="branches"
        :status-options="statusOptions"
        labeled
      />
    </div>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button variant="subtle" @click="closeAdvanced">{{
          t("common.cancel")
        }}</Button>
        <Button variant="solid" @click="applyAdvanced">{{
          t("pages.reports.apply")
        }}</Button>
      </div>
    </template>
  </ModalPanel>

  <AttendanceDayDialog
    v-if="day"
    :day="day"
    :work-date="filters.workDate"
    :branch-id="filters.branchId"
    :active-templates="activeTemplates"
    @close="day = null"
    @saved="
      day = null;
      refresh();
    "
  />
  <ModalPanel
    :open="bulkOpen"
    :title="t('attendance.assignAttendance')"
    :close-on-backdrop="!saving"
    @close="closeBulk"
  >
    <form
      id="bulk-attendance-form"
      class="space-y-4"
      @submit.prevent="submitBulk"
    >
      <div class="space-y-1 text-sm text-ink-gray-6">
        <p class="m-0">
          {{ t("attendance.bulkAction", { count: selected.length }) }}
        </p>
        <p class="m-0">
          {{ attendanceDate(filters.workDate)
          }}<template v-if="branchName"> · {{ branchName }}</template>
        </p>
      </div>
      <Checkbox
        v-if="canMarkWholeDay"
        v-model="bulkWholeDayOff"
        :label="t('attendance.fullDayOff')"
        :disabled="saving"
      />
      <fieldset v-if="!bulkWholeDayOff" class="space-y-3">
        <Select
          v-if="bulkColumns.some((shift) => !shift.blocked)"
          :model-value="commonBulkMark"
          :options="bulkOptions"
          :label="t('attendance.setAllShifts')"
          :disabled="saving"
          @update:model-value="markAllShifts"
        />
        <div
          v-for="shift in bulkColumns"
          :key="shift.id"
          class="flex items-center justify-between gap-3"
        >
          <div class="text-sm font-medium">{{ shift.name }}</div>
          <Badge
            v-if="shift.blocked"
            theme="blue"
            :label="t('attendance.noEligibleShiftMarks')"
          />
          <Select
            v-else
            :model-value="bulkDraft[shift.id] ?? ''"
            :options="bulkOptions"
            class="w-40"
            :aria-label="shift.name"
            :disabled="saving"
            @update:model-value="setBulkShift(shift.id, $event)"
          />
        </div>
      </fieldset>
      <p
        v-if="bulkRecords.length"
        class="m-0 text-sm text-ink-gray-6"
        aria-live="polite"
      >
        {{
          t("attendance.assignmentBulkCoverage", {
            count: bulkRecords.length,
            selected: selected.length,
          })
        }}
      </p>
      <Alert v-if="saveError" theme="red" :title="saveError" />
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button
          :label="t('common.cancel')"
          :disabled="saving"
          @click="closeBulk"
        />
        <Button
          form="bulk-attendance-form"
          type="submit"
          variant="solid"
          :label="t('common.save')"
          :loading="saving"
          :disabled="!bulkRecords.length"
        />
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import {
  Alert,
  Badge,
  BottomSheet,
  Button,
  Checkbox,
  LoadingText,
  Select,
  TextInput,
} from "frappe-ui";
import {
  CalendarClock,
  RotateCcw,
  Search,
  SlidersHorizontal,
} from "lucide-vue-next";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import { attendanceStatuses } from "../../../../../shared/employeeAttendance";
import ModalPanel from "../../components/ModalPanel.vue";
import PageHeader from "../../components/PageHeader.vue";
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import { useWorkspaceShell } from "../../composables/workspaceShellContext";
import AttendanceDayDialog from "./components/AttendanceDayDialog.vue";
import EmployeeAvatar from "./components/EmployeeAvatar.vue";
import AttendanceFilterFields from "./components/AttendanceFilterFields.vue";
import AttendanceShiftCell from "./components/AttendanceShiftCell.vue";
import { attendanceDate, statusTheme } from "./composables/useAttendance";
import { useAttendanceRegister } from "./composables/useAttendanceRegister";

const { t } = useI18n();
const { isMobile } = useWorkspaceShell();
const {
  store,
  branches,
  filters,
  today,
  search,
  activeFilterCount,
  hasFilters,
  clearFilters,
  statusOptions,
  advancedOpen,
  advancedDraft,
  openAdvanced,
  closeAdvanced,
  applyAdvanced,
  restoreFilterFocus,
  page,
  pageSize,
  rows,
  total,
  counts,
  shiftColumns,
  loading,
  error,
  load,
  optionsLoading,
  optionsError,
  loadOptions,
  activeTemplates,
  selected,
  selectable,
  canSelect,
  allSelected,
  selectAll,
  toggle,
  day,
  bulkOpen,
  bulkDraft,
  bulkWholeDayOff,
  bulkOptions,
  bulkColumns,
  bulkRecords,
  canMarkWholeDay,
  activeCell,
  markAllShifts,
  setBulkShift,
  shiftStatus,
  canMarkShift,
  markShift,
  openBulk,
  submitBulk,
  saving,
  saveError,
  refresh,
} = useAttendanceRegister();

const branchName = computed(
  () =>
    branches.value.find((branch) => branch.value === filters.value.branchId)
      ?.label ?? "",
);
const countKeys = ["total", ...attendanceStatuses] as const;
const commonBulkMark = computed(() => {
  const editable = bulkColumns.value.filter((shift) => !shift.blocked);
  const first = editable[0] && bulkDraft.value[editable[0].id];
  return first && editable.every((shift) => bulkDraft.value[shift.id] === first)
    ? first
    : "";
});
function closeBulk() {
  if (saving.value) return;
  bulkOpen.value = false;
  saveError.value = "";
}
</script>

<style scoped>
.attendance-filter-card {
  container-type: inline-size;
}
.attendance-compact-context {
  display: none;
}
@container (max-width: 920px) {
  .attendance-filter-action-label {
    display: none;
  }
}
@container (max-width: 670px) {
  .attendance-inline-filters {
    display: none;
  }
  .attendance-compact-context {
    display: flex;
  }
}
</style>
