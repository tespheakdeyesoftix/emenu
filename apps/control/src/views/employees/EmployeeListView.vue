<template>
  <PageHeader :title="t('nav.employees')">
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      :label="t('pages.orders.refresh')"
      variant="subtle"
      size="lg"
      :loading="loading || optionsLoading"
      @click="refresh"
    />
    <PageCreateActions
      v-if="!store.isReadOnly"
      :actions="[
        {
          label: t('employee.new'),
          disabled: !canCreate || opening,
          onClick: addEmployee,
        },
      ]"
    />
    <Dropdown :options="pageActions" align="end">
      <template #trigger>
        <Button
          variant="ghost"
          size="lg"
          icon="lucide-ellipsis"
          :aria-label="t('common.moreActions')"
          :title="t('common.moreActions')"
        />
      </template>
    </Dropdown>
  </PageHeader>

  <section
    class="employee-filter-card card p-4 sm:p-5"
    :aria-label="t('employee.filters')"
  >
    <div ref="filterRow" class="flex min-w-0 flex-nowrap items-center gap-2.5">
      <div class="min-w-0 max-w-[14rem] flex-1">
        <TextInput
          v-model="search"
          type="search"
          size="lg"
          variant="outline"
          class="w-full min-w-0"
          :aria-label="t('common.search')"
          :placeholder="t('employee.search')"
          :maxlength="120"
        >
          <template #prefix><Search :size="16" aria-hidden="true" /></template>
        </TextInput>
      </div>
      <EmployeeFilterFields
        v-model="filterValues"
        :fields="inlineKeys"
        :choices="choices"
      />
      <div
        ref="filterActions"
        class="ml-auto flex shrink-0 items-center gap-2.5"
      >
        <Button
          id="employee-advanced-filters"
          variant="subtle"
          size="lg"
          class="shrink-0"
          :aria-label="t('sales.advancedFilters')"
          :title="t('sales.advancedFilters')"
          aria-haspopup="dialog"
          :aria-expanded="advancedOpen"
          :aria-controls="advancedOpen ? 'employee-filter-options' : undefined"
          @click="openAdvanced"
        >
          <template #prefix
            ><SlidersHorizontal :size="16" aria-hidden="true"
          /></template>
          <span class="employee-filter-action-label">{{
            t("sales.advancedFilters")
          }}</span>
          <Badge
            v-if="activeOverflowCount"
            :label="String(activeOverflowCount)"
            theme="blue"
          />
        </Button>
        <Button
          variant="ghost"
          size="lg"
          class="shrink-0"
          :disabled="!hasFilters"
          :aria-label="t('pages.orders.clearFilters')"
          :title="t('pages.orders.clearFilters')"
          @click="clearFilters"
        >
          <template #prefix
            ><RotateCcw :size="15" aria-hidden="true"
          /></template>
          <span class="employee-filter-action-label">{{
            t("pages.orders.clearFilters")
          }}</span>
        </Button>
      </div>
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

  <Alert
    v-if="options && !canCreate && !store.isReadOnly"
    theme="amber"
    class="mt-4"
    :title="t('employee.noActiveBranches')"
  />
  <section class="card mt-5 overflow-hidden" :aria-busy="loading">
    <LoadingText
      v-if="loading"
      :text="t('common.loading')"
      role="status"
      class="sr-only"
    />
    <div v-if="error" class="p-5">
      <Alert theme="red" :title="error" />
      <Button variant="subtle" class="mt-3" @click="load(page)">{{
        t("common.tryAgain")
      }}</Button>
    </div>
    <div
      v-else-if="loading && !rows.length"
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
      v-else-if="!rows.length"
      class="flex flex-col items-center px-6 py-16 text-center"
    >
      <div class="mb-4 rounded-2xl bg-surface-gray-2 p-4 text-ink-gray-5">
        <ContactRound :size="26" aria-hidden="true" />
      </div>
      <h3 class="m-0 text-lg font-semibold text-ink-gray-9">
        {{ t(hasFilters ? "employee.noMatches" : "employee.empty") }}
      </h3>
      <p class="mb-0 mt-2 text-sm text-ink-gray-5">
        {{ t(hasFilters ? "sales.adjustFilters" : "employee.emptyHelp") }}
      </p>
      <Button
        v-if="hasFilters"
        variant="subtle"
        class="mt-5"
        @click="clearFilters"
        >{{ t("pages.orders.clearFilters") }}</Button
      >
    </div>
    <div v-else class="overflow-x-auto" :class="{ 'opacity-60': loading }">
      <ResponsiveListView
        card-action
        :columns="columns"
        :rows="rows"
        row-key="id"
        :options="rowOptions"
        :style="{ minWidth: gridMinWidth + 'px' }"
        class="!w-full p-2 [&_button:focus-visible]:outline [&_button:focus-visible]:outline-2 [&_button:focus-visible]:-outline-offset-2 [&_button:focus-visible]:outline-outline-gray-4"
      >
        <template #cell="{ column, row }">
          <template v-if="column.key === 'actions'">
            <Button
              v-if="row.canEdit"
              type="button"
              variant="ghost"
              size="lg"
              icon="lucide-pencil"
              :aria-label="t('employee.editTitle', { name: row.employeeName })"
              :title="t('common.edit')"
              :loading="pendingEditId === row.id"
              :disabled="opening"
              @click.stop="editFromList(row)"
            />
          </template>
          <component
            v-else
            :is="isRowLabel(column.key) ? Button : 'div'"
            v-bind="isRowLabel(column.key)
              ? { type: 'button', variant: 'ghost', size: 'lg', 'aria-label': row.employeeName }
              : {}"
            :class="isRowLabel(column.key) ? 'w-full !justify-start !px-0' : 'min-w-0'"
          >
            <span
              v-if="column.key === 'employeeName'"
              class="flex min-w-0 items-center gap-2.5"
            >
              <EmployeeAvatar :employee="row" />
              <span class="truncate text-base-medium" :title="row.employeeName">{{
                row.employeeName
              }}</span>
            </span>
            <span
              v-else-if="column.key === 'employeeCode'"
              class="block truncate font-mono text-sm font-medium"
              :title="row.employeeCode"
              >{{ row.employeeCode }}</span
            >
            <Badge
              v-else-if="column.key === 'status'"
              :theme="row.status === 'active' ? 'green' : 'gray'"
              :label="cell(row, column.key)"
            />
            <span
              v-else
              class="block truncate text-base"
              :title="cell(row, column.key)"
              >{{ cell(row, column.key) || "—" }}</span
            >
          </component>
        </template>
      </ResponsiveListView>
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
          @click="load(page - 1)"
          >{{ t("pages.orders.previous") }}</Button
        >
        <span class="px-2 text-sm text-ink-gray-6">{{
          t("pages.orders.page", { page })
        }}</span>
        <Button
          variant="subtle"
          :disabled="loading || !hasMore"
          @click="load(page + 1)"
          >{{ t("pages.orders.next") }}</Button
        >
      </div>
    </div>
  </section>

  <EmployeeDetailDialog
    v-if="selectedEmployeeId && options && !pendingEditId && !editor"
    :profile="detail"
    :attendance-branch-id="filterValues.branchId"
    :options="options"
    :loading="opening"
    :error="profileError"
    :can-previous="canPrevious"
    :can-next="canNext"
    :navigation-loading="navigationLoading"
    :navigation-error="navigationError"
    @previous="previous"
    @next="next"
    @retry="loadDetail"
    @close="closeDetail"
    @edit="editEmployee"
    @deleted="employeeDeleted"
  />
  <EmployeeProfileDialog
    v-if="editor && options"
    :profile="editor.profile"
    :options="options"
    :can-previous="canPrevious"
    :can-next="canNext"
    :navigation-loading="opening || navigationLoading"
    :navigation-error="profileError || navigationError"
    @previous="previous"
    @next="next"
    @close="closeEditor"
    @change="employeeSaved"
  />

  <BottomSheet
    v-if="mobile"
    v-model:open="advancedOpen"
    :title="t('sales.advancedFilters')"
    @after-leave="restoreFilterFocus"
  >
    <form
      id="employee-filter-options"
      data-no-sheet-drag
      @submit.prevent="applyAdvanced"
    >
      <div class="grid gap-4 px-5 pb-5 pt-2">
        <EmployeeFilterFields
          v-model="advancedDraft"
          :fields="advancedKeys"
          :choices="choices"
          in-modal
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
    size="large"
    @close="closeAdvanced"
  >
    <div id="employee-filter-options" class="grid gap-4 sm:grid-cols-2">
      <EmployeeFilterFields
        v-model="advancedDraft"
        :fields="advancedKeys"
        :choices="choices"
        in-modal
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

  <ModalPanel
    :open="columnsOpen"
    :title="t('sales.showHideColumns')"
    size="large"
    @close="columnsOpen = false"
  >
    <ListColumnPicker
      v-model="visibleColumns"
      :definitions="employeeDirectoryColumns"
      :group-labels="employeeColumnGroups"
      :reset-keys="defaultEmployeeColumns"
    />
    <template #footer>
      <div class="flex justify-end">
        <Button variant="solid" @click="columnsOpen = false">{{
          t("common.close")
        }}</Button>
      </div>
    </template>
  </ModalPanel>

  <ModalPanel
    :open="Boolean(exportContext)"
    :title="t('employee.exportTitle')"
    size="large"
    :close-on-backdrop="!exporting"
    @close="closeExport"
  >
    <div v-if="exportContext" class="space-y-5">
      <div class="grid gap-4 sm:grid-cols-2">
        <Select
          v-model="exportFormat"
          size="lg"
          variant="outline"
          :label="t('sales.exportFormat')"
          :disabled="exporting"
          :options="[
            { value: 'xlsx', label: 'Excel (.xlsx)' },
            { value: 'csv', label: 'CSV (.csv)' },
          ]"
        />
        <Select
          v-model="exportScope"
          size="lg"
          variant="outline"
          :label="t('sales.exportScope')"
          :disabled="exporting"
          :options="[
            {
              value: 'page',
              label: t('employee.exportCurrent', {
                count: exportContext.pageCount,
              }),
            },
            {
              value: 'all',
              label: t('employee.exportAll', { count: exportContext.total }),
            },
          ]"
        />
      </div>
      <ListColumnPicker
        v-model="exportColumns"
        :definitions="employeeDirectoryColumns"
        :group-labels="employeeColumnGroups"
        :reset-keys="visibleColumns"
        reset-label="sales.useVisibleColumns"
        :disabled="exporting"
      />
      <p
        v-if="exporting"
        class="m-0 text-sm text-ink-gray-6"
        role="status"
        aria-live="polite"
      >
        {{
          t("employee.exportProgress", {
            count: exportProgress,
            total:
              exportScope === "all"
                ? exportContext.total
                : exportContext.pageCount,
          })
        }}
      </p>
      <Alert v-if="exportError" theme="red" :title="exportError" />
    </div>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button variant="subtle" @click="closeExport">{{
          t("common.cancel")
        }}</Button>
        <Button
          variant="solid"
          :loading="exporting"
          :disabled="!exportColumns.length"
          @click="download"
        >
          <template #prefix><Download :size="16" /></template
          >{{ t("sales.exportDownload") }}
        </Button>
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
  Dropdown,
  LoadingText,
  Select,
  TextInput,
} from "frappe-ui";
import {
  ContactRound,
  Download,
  RotateCcw,
  Search,
  SlidersHorizontal,
} from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import ListColumnPicker from "../../components/ListColumnPicker.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import PageHeader from "../../components/PageHeader.vue";
import PageCreateActions from "../../components/PageCreateActions.vue";
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import ResponsiveListView from "../../components/ResponsiveListView.vue";
import { useWorkspaceShell } from "../../composables/workspaceShellContext";
import EmployeeFilterFields from "./components/EmployeeFilterFields.vue";
import EmployeeAvatar from "./components/EmployeeAvatar.vue";
import EmployeeDetailDialog from "./components/EmployeeDetailDialog.vue";
import EmployeeProfileDialog from "./components/EmployeeProfileDialog.vue";
import {
  defaultEmployeeColumns,
  employeeColumnGroups,
  employeeDirectoryColumns,
} from "./employeeListOptions";
import { useEmployeeList } from "./composables/useEmployeeList";

const { t } = useI18n();
const { isMobile } = useWorkspaceShell();
const {
  store,
  options,
  rows,
  pageSize,
  page,
  total,
  hasMore,
  loading,
  optionsLoading,
  error,
  optionsError,
  profileError,
  opening,
  pendingEditId,
  detail,
  loadDetail,
  navigation,
  editor,
  editEmployee,
  editFromList,
  addEmployee,
  employeeSaved,
  closeEditor,
  employeeDeleted,
  canCreate,
  filterValues,
  search,
  choices,
  filterRow,
  filterActions,
  inlineKeys,
  mobile,
  advancedKeys,
  activeOverflowCount,
  hasFilters,
  advancedOpen,
  advancedDraft,
  openAdvanced,
  closeAdvanced,
  applyAdvanced,
  restoreFilterFocus,
  clearFilters,
  load,
  loadOptions,
  refresh,
  rowOptions,
  columnsOpen,
  visibleColumns,
  columns,
  gridMinWidth,
  cell,
  exporter,
  pageActions,
} = useEmployeeList();
const isRowLabel = (key: string) => !isMobile.value && key === columns.value[0]?.key;
const {
  selectedId: selectedEmployeeId,
  canPrevious,
  canNext,
  navigationLoading,
  navigationError,
  previous,
  next,
  close: closeDetail,
} = navigation;
const {
  context: exportContext,
  format: exportFormat,
  scope: exportScope,
  columns: exportColumns,
  exporting,
  progress: exportProgress,
  error: exportError,
  close: closeExport,
  download,
} = exporter;
</script>

<style scoped>
.employee-filter-card {
  container-type: inline-size;
}
@container (max-width: 640px) {
  .employee-filter-action-label {
    display: none;
  }
}
</style>
