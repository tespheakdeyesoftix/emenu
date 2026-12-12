<template>
  <PageHeader :title="title">
    <Button
      id="payroll-summary-print-trigger"
      variant="outline"
      size="lg"
      icon="lucide-printer"
      :aria-label="t('saleSummary.print.action')"
      :title="t('saleSummary.print.action')"
      aria-haspopup="dialog"
      :aria-expanded="printOpen"
      :disabled="!report || busy || !!error"
      @click="showPrint"
    />
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      :label="t('saleSummary.refresh')"
      variant="outline"
      size="lg"
      :loading="busy"
      @click="load(report?.pagination.page || 1)"
    />
    <Dropdown :options="reportActions" align="end">
      <template #trigger>
        <Button
          id="payroll-summary-actions"
          variant="outline"
          size="lg"
          icon="lucide-ellipsis"
          :loading="exporting"
          :aria-label="t('common.moreActions')"
          :title="t('common.moreActions')"
        />
      </template>
      <template #item-suffix="{ item }">
        <Switch
          v-if="item.switch"
          :model-value="item.switchValue"
          :disabled="item.disabled"
          :aria-label="item.label"
          @update:model-value="(value) => item.switch && item.onClick?.(value)"
        />
      </template>
    </Dropdown>
  </PageHeader>

  <SaleSummaryPrintOptions
    v-model:open="printOpen"
    :options="printOptions"
    :columns="printColumns"
    :busy="printBusy"
    :error="printError"
    @column="togglePrintColumn"
    @print="printReport"
    @closed="restorePrintFocus"
  />

  <PayrollSummaryColumnPicker
    v-model:open="columnsOpen"
    :groups="columnGroups"
    :visible="shownKeys"
    @toggle="toggleColumns"
    @closed="restoreActionsFocus"
  />

  <div class="space-y-5 pb-8">
    <p v-if="exporting" role="status" class="text-sm text-slate-500">
      {{ t("saleSummary.exporting") }}
    </p>
    <div
      v-if="exportError"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-2 rounded-lg bg-red-50 p-3 text-sm text-red-700"
    >
      <span>{{ exportError }}</span>
      <Button
        variant="outline"
        :disabled="busy || !!error"
        @click="exportExcel"
        >{{ t("saleSummary.retry") }}</Button
      >
    </div>

    <PayrollSummaryGroupPicker
      v-model="group"
      :mobile="mobile"
      :options="groupOptions"
    />
    <div
      v-if="mobile"
      class="flex items-center justify-between gap-3 rounded-xl border border-slate-200 bg-white p-3"
    >
      <span class="text-xs text-slate-500">{{ dateScope }}</span>
      <Button
        id="payroll-summary-filter-trigger"
        variant="outline"
        size="lg"
        aria-haspopup="dialog"
        :aria-expanded="filterSheetOpen"
        @click="filterSheetOpen = true"
      >
        <template #prefix><SlidersHorizontal :size="16" /></template>
        {{ t("saleSummary.filters") }}
      </Button>
    </div>
    <PayrollSummaryFilters
      v-else
      v-bind="filterProps"
      v-on="filterEvents"
      @advanced="openAdvancedSearch"
    />
    <BottomSheet
      v-if="mobile"
      v-model:open="filterSheetOpen"
      :title="t('saleSummary.filters')"
      @after-leave="restoreFilterFocus"
    >
      <PayrollSummaryFilters
        sheet
        v-bind="filterProps"
        v-on="filterEvents"
        @advanced="openAdvancedSearch"
        @close="filterSheetOpen = false"
      />
    </BottomSheet>
    <Dialog
      v-model:open="advancedOpen"
      :title="t('saleSummary.advanced')"
      size="2xl"
      @after-leave="restoreAdvancedFocus"
    >
      <PayrollSummaryFilters
        modal
        v-bind="filterProps"
        v-on="filterEvents"
        @close="advancedOpen = false"
      />
    </Dialog>
    <p v-if="dirty" class="!mt-2 text-xs text-amber-700" role="status">
      {{ t("saleSummary.pending") }}
    </p>

    <div
      v-if="optionsError"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-2 rounded-lg bg-amber-50 p-3 text-sm text-amber-800"
    >
      <span>{{ optionsError }}</span>
      <Button variant="outline" @click="loadOptions">{{
        t("saleSummary.retry")
      }}</Button>
    </div>
    <div
      v-if="error"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-red-100 bg-red-50 p-4 text-sm text-red-800"
    >
      <span>{{ error }}</span>
      <Button variant="outline" @click="load()">{{
        t("saleSummary.retry")
      }}</Button>
    </div>
    <div
      v-if="busy"
      role="status"
      class="flex items-center gap-2 text-sm text-teal-800"
    >
      <RefreshCw :size="15" class="animate-spin" />{{
        t("saleSummary.loading")
      }}
    </div>

    <div
      v-if="report && !error"
      class="space-y-5"
      :aria-busy="busy"
      :class="{ 'pointer-events-none opacity-50': busy }"
    >
      <div
        class="flex flex-wrap items-center justify-between gap-2 text-xs text-slate-500"
      >
        <span class="font-medium">{{ dateScope }}</span>
        <span>{{ t("saleSummary.updated", { time: updatedAt }) }}</span>
      </div>
      <SaleReportKpis v-if="showKpis" :metrics="metrics" />
      <SaleSummaryChart
        v-if="showChart"
        v-model:chart-type="chartType"
        v-model:show-values="chartShowValues"
        v-model:show-data="chartDataOpen"
        :type-options="chartTypes"
        :mobile="mobile"
        :rows="chartRows"
        interval="month"
        :period-label="t('payrollSummary.periodStart')"
        :title="t('payrollSummary.trend')"
        :subtitle="t('payrollSummary.trendHelp', { currency: chartCurrency })"
        data-trigger-id="payroll-summary-chart-data-trigger"
        :config="chartConfig"
        :selected-metrics="chartMetrics"
        :metric-options="metricOptions"
        :format-metric="metricFormat"
        @metric="toggleMetric"
        @hide-metrics="hideMetrics"
        @closed="restoreChartFocus"
      />
      <SaleSummaryBreakdown
        v-if="tableProps"
        v-model:sort-by="sortBy"
        v-model:sort-dir="sortDir"
        v-model:page-size="pageSize"
        v-bind="tableProps"
        @sort="sortColumn"
        @page="load"
        @expand="tableExpanded = true"
      />
    </div>
  </div>

  <ModalPanel
    v-if="tableProps"
    :open="tableExpanded"
    :title="tableProps.title"
    fullscreen
    @close="closeExpandedTable"
  >
    <p
      v-if="error"
      role="alert"
      class="mb-3 rounded-lg bg-red-50 p-3 text-sm text-red-700"
    >
      {{ error }}
    </p>
    <p v-if="busy" role="status" class="mb-3 text-sm text-slate-500">
      {{ t("saleSummary.loading") }}
    </p>
    <SaleSummaryBreakdown
      expanded
      v-model:sort-by="sortBy"
      v-model:sort-dir="sortDir"
      v-model:page-size="pageSize"
      v-bind="tableProps"
      @sort="sortColumn"
      @page="load"
    />
  </ModalPanel>
</template>

<script setup lang="ts">
import { computed, nextTick } from "vue";
import { useI18n } from "vue-i18n";
import { BottomSheet, Button, Dialog, Dropdown, Switch } from "frappe-ui";
import { RefreshCw, SlidersHorizontal } from "lucide-vue-next";
import PageHeader from "../../../components/PageHeader.vue";
import ResponsiveActionButton from "../../../components/ResponsiveActionButton.vue";
import ModalPanel from "../../../components/ModalPanel.vue";
import SaleReportKpis from "../../reports/sale_reports/components/SaleReportKpis.vue";
import SaleSummaryChart from "../../reports/sale_reports/components/SaleSummaryChart.vue";
import SaleSummaryBreakdown from "../../reports/sale_reports/components/SaleSummaryBreakdown.vue";
import SaleSummaryPrintOptions from "../../reports/sale_reports/components/SaleSummaryPrintOptions.vue";
import PayrollSummaryFilters from "./components/PayrollSummaryFilters.vue";
import PayrollSummaryGroupPicker from "./components/PayrollSummaryGroupPicker.vue";
import PayrollSummaryColumnPicker from "./components/PayrollSummaryColumnPicker.vue";
import { usePayrollSummaryReport } from "./composables/usePayrollSummaryReport";

const { t } = useI18n();
const title = computed(() => t("payrollSummary.title"));
const {
  report,
  loading,
  loadingOptions,
  error,
  optionsError,
  load,
  loadOptions,
  reportActions,
  columnsOpen,
  columnGroups,
  shownKeys,
  toggleColumns,
  exporting,
  exportError,
  exportExcel,
  printOpen,
  printOptions,
  printColumns,
  printBusy,
  printError,
  showPrint,
  togglePrintColumn,
  printReport,
  restorePrintFocus,
  group,
  groupOptions,
  draft,
  dirty,
  validation,
  branchOptions,
  statusOptions,
  mobile,
  filterSheetOpen,
  advancedOpen,
  openAdvancedSearch,
  restoreFilterFocus,
  restoreAdvancedFocus,
  dateScope,
  apply,
  reset,
  preset,
  showKpis,
  metrics,
  showChart,
  chartType,
  chartTypes,
  chartShowValues,
  chartDataOpen,
  chartRows,
  chartConfig,
  chartCurrency,
  chartMetrics,
  metricOptions,
  metricFormat,
  toggleMetric,
  hideMetrics,
  updatedAt,
  tableExpanded,
  sortBy,
  sortDir,
  sortColumn,
  sortOptions,
  pageSize,
  visibleColumns,
  totalRows,
  columnLabel,
  cell,
} = usePayrollSummaryReport();
const busy = computed(() => loading.value || loadingOptions.value);
const filterProps = computed(() => ({
  draft,
  branchOptions: branchOptions.value,
  statusOptions: statusOptions.value,
  loading: busy.value,
  validation: validation.value,
}));
const filterEvents = { apply, reset, preset };
const tableProps = computed(
  () =>
    report.value && {
      report: report.value,
      totals: totalRows.value,
      columns: visibleColumns.value,
      title: t("payrollSummary.breakdown"),
      help: t("payrollSummary.breakdownHelp"),
      reportTitle: title.value,
      emptyTitle: t("payrollSummary.empty"),
      expandId: "payroll-summary-expand-trigger",
      highlightColumn: "net_minor",
      loading: busy.value,
      sortOptions: sortOptions.value,
      columnLabel,
      cell,
    },
);
async function closeExpandedTable() {
  tableExpanded.value = false;
  await nextTick();
  document.getElementById("payroll-summary-expand-trigger")?.focus();
}
function restoreChartFocus() {
  if (!chartDataOpen.value)
    document.getElementById("payroll-summary-chart-data-trigger")?.focus();
}
function restoreActionsFocus() {
  document.getElementById("payroll-summary-actions")?.focus();
}
</script>
