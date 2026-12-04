<template>
  <PageHeader :title="title">
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      :label="t('pages.orders.refresh')"
      variant="subtle"
      size="lg"
      :loading="loading"
      @click="load()"
    />
  </PageHeader>
  <section class="card p-4 sm:p-5" :aria-label="t('operations.filters')">
    <div
      class="grid min-w-0 grid-cols-1 gap-3 sm:grid-cols-2 xl:flex xl:flex-wrap xl:items-end"
    >
      <TextInput
        v-model="search"
        type="search"
        size="lg"
        variant="outline"
        class="min-w-0 xl:w-60"
        :aria-label="t('common.search')"
        :placeholder="
          t(isDay ? 'operations.searchDays' : 'operations.searchShifts')
        "
        :maxlength="120"
      >
        <template #prefix><Search :size="16" /></template>
      </TextInput>
      <DateRangePicker
        v-model="dateRange"
        :open-on-focus="false"
        size="lg"
        variant="outline"
        format="DD/MM/YYYY"
        class="min-w-0 xl:w-60"
        :aria-label="t('sales.dateRange')"
        :placeholder="t('sales.dateRange')"
      >
        <template #prefix><CalendarDays :size="16" /></template>
        <template #actions="{ fromDate, clear }">
          <Button
            variant="ghost"
            :label="t('common.clear')"
            :disabled="!fromDate"
            @click="clear"
          />
        </template>
      </DateRangePicker>
      <Select
        v-model="status"
        size="lg"
        variant="outline"
        :options="statusOptions"
        :aria-label="t('pages.orders.status')"
        class="min-w-0 xl:w-36"
      />
      <Select
        v-model="branchId"
        size="lg"
        variant="outline"
        :options="branchOptions"
        :aria-label="t('sales.columns.branch')"
        class="min-w-0 xl:w-44"
      />
      <Select
        v-if="!isDay"
        v-model="profileId"
        size="lg"
        variant="outline"
        :options="profileOptions"
        :aria-label="t('selling.profile')"
        class="min-w-0 xl:w-44"
      />
      <Button
        variant="ghost"
        size="lg"
        :disabled="!hasFilters"
        class="xl:ml-auto"
        @click="clearFilters"
      >
        <template #prefix><RotateCcw :size="15" /></template
        >{{ t("pages.orders.clearFilters") }}
      </Button>
    </div>
    <div
      v-if="optionsError"
      role="alert"
      class="mt-3 flex flex-wrap items-center gap-2 text-sm text-ink-red-4"
    >
      <span>{{ optionsError }}</span>
      <Button variant="ghost" :loading="optionsLoading" @click="loadOptions">{{
        t("common.tryAgain")
      }}</Button>
    </div>
  </section>
  <section class="card mt-5 overflow-hidden" :aria-busy="loading">
    <LoadingText
      v-if="loading"
      :text="t('common.loading')"
      role="status"
      class="sr-only"
    />
    <div v-if="error" class="p-5">
      <Alert theme="red" :title="error" />
      <Button variant="subtle" class="mt-3" @click="load()">{{
        t("common.tryAgain")
      }}</Button>
    </div>
    <div
      v-else-if="loading && !records.length"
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
      v-else-if="!records.length"
      class="flex flex-col items-center px-6 py-16 text-center"
    >
      <div class="mb-4 rounded-2xl bg-surface-gray-2 p-4 text-ink-gray-5">
        <CalendarClock :size="26" />
      </div>
      <h3 class="m-0 text-lg font-semibold text-ink-gray-9">
        {{
          t(
            hasFilters
              ? "operations.noMatches"
              : isDay
                ? "operations.noDays"
                : "operations.noShifts",
          )
        }}
      </h3>
      <p class="mb-0 mt-2 text-sm text-ink-gray-5">
        {{ t(hasFilters ? "sales.adjustFilters" : "operations.emptyHelp") }}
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
        :columns="columns"
        :rows="records"
        row-key="id"
        :options="listOptions"
        class="!w-full min-w-[1360px] p-2 [&_button:focus-visible]:outline [&_button:focus-visible]:outline-2 [&_button:focus-visible]:-outline-offset-2 [&_button:focus-visible]:outline-outline-gray-4"
      >
        <template #cell="{ column, row, item }">
          <Button
            v-if="column.key === 'id'"
            variant="ghost"
            class="block truncate font-mono text-sm font-medium"
            :title="fullReference(row)"
            @click.stop="isDay ? openDay(row.id) : openShift(row.id)"
            @keydown.enter.stop
            @keydown.space.stop
            >{{ reference(row) }}</Button
          >
          <span
            v-else-if="column.key === 'business_date'"
            class="block truncate text-base"
            >{{ formatBusinessDate(row.business_date) }}</span
          >
          <div v-else-if="column.key === 'location'" class="min-w-0">
            <p class="m-0 truncate text-base-medium">
              {{ isDay ? row.branch_name : row.profile_name }}
            </p>
            <p v-if="!isDay" class="m-0 mt-1 truncate text-sm text-ink-gray-5">
              {{ row.branch_name }}
            </p>
          </div>
          <Badge
            v-else-if="column.key === 'status'"
            :theme="row.closed_at ? 'gray' : 'green'"
            :label="t(row.closed_at ? 'operations.closed' : 'operations.open')"
          />
          <span
            v-else-if="column.key === 'opened_at' || column.key === 'closed_at'"
            class="block truncate text-sm text-ink-gray-5"
            :title="row.timezone"
            >{{ time(row[column.key], row) }}</span
          >
          <div v-else-if="column.key === 'shift_count'" class="min-w-0">
            <span class="tabular-nums">{{ row.shift_count }}</span>
            <p
              v-if="row.open_shift_count"
              class="m-0 mt-1 text-sm text-ink-green-4"
            >
              {{ t("operations.openShifts", { count: row.open_shift_count }) }}
            </p>
          </div>
          <Badge
            v-else-if="column.key === 'variance_rows' && row.closed_at"
            :theme="row.variance_rows ? 'red' : 'green'"
            :label="String(row.variance_rows)"
          />
          <span
            v-else-if="column.key === 'variance_rows'"
            class="text-ink-gray-5"
            >—</span
          >
          <Button
            v-else-if="column.key === 'report'"
            variant="subtle"
            :aria-label="
              t('operations.report.viewReference', {
                reference: reference(row),
              })
            "
            @click.stop="openReport(kind, row.id)"
            @keydown.enter.stop
            @keydown.space.stop
          >
            <template #prefix><FileText :size="14" /></template
            >{{ t("operations.report.viewReport") }}
          </Button>
          <span
            v-else
            class="block truncate text-base"
            :title="String(item ?? '')"
            >{{ item ?? "—" }}</span
          >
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
  <ComWorkingDayDetail
    v-if="selectedDayId"
    :working-day-id="selectedDayId"
    @close="selectedDayId = ''"
    @select-shift="openShift"
  />
  <ComCashierShiftDetail
    v-if="selectedShiftId"
    :cashier-shift-id="selectedShiftId"
    @close="selectedShiftId = ''"
    @select-day="openDay"
  />
  <OperationSummaryPreview
    v-model:report-type="reportType"
    :report-type-options="reportTypeOptions"
    v-model:paper="paper"
    :paper-options="paperOptions"
    :open="reportOpen"
    :title="reportTitle"
    :html="previewHtml"
    :loading="reportLoading"
    :printing="printing"
    :error="reportError"
    :section-options="sectionOptions"
    @section="toggleSection"
    @close="closeReport"
    @retry="loadReport"
    @print="printReport"
  />
</template>

<script setup lang="ts">
import ResponsiveActionButton from "../../../components/ResponsiveActionButton.vue";
import {
  Alert,
  Badge,
  Button,
  DateRangePicker,
  LoadingText,
  Select,
  TextInput,
} from "frappe-ui";
import ResponsiveListView from "../../../components/ResponsiveListView.vue";
import { CalendarClock, CalendarDays, FileText, RotateCcw, Search } from "lucide-vue-next";
import type { OperationKind } from "../../../../../../shared/posOperations";
import PageHeader from "../../../components/PageHeader.vue";
import ComWorkingDayDetail from "../../working_days/components/ComWorkingDayDetail.vue";
import ComCashierShiftDetail from "../../cashier_shifts/components/ComCashierShiftDetail.vue";
import { useOperationsList } from "../composables/useOperationsList";
import { useOperationSummaryPrint } from "../composables/useOperationSummaryPrint";
import OperationSummaryPreview from "./OperationSummaryPreview.vue";
const props = defineProps<{ kind: OperationKind }>();
const {
  t,
  isDay,
  title,
  search,
  dateRange,
  status,
  branchId,
  profileId,
  records,
  loading,
  error,
  optionsLoading,
  optionsError,
  page,
  total,
  hasMore,
  pageSize,
  hasFilters,
  branchOptions,
  profileOptions,
  statusOptions,
  columns,
  listOptions,
  selectedDayId,
  selectedShiftId,
  openDay,
  openShift,
  time,
  reference,
  fullReference,
  formatBusinessDate,
  load,
  loadOptions,
  clearFilters,
} = useOperationsList(props.kind);
const {
  reportOpen,
  reportType,
  reportTypeOptions,
  sectionOptions,
  toggleSection,
  paper,
  paperOptions,
  reportLoading,
  reportError,
  printing,
  reportTitle,
  previewHtml,
  openReport,
  closeReport,
  loadReport,
  printReport,
} = useOperationSummaryPrint();
</script>
