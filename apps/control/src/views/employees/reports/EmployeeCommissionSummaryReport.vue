<template>
  <PageHeader :title="title">
    <Button
      id="employee-commission-print"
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
      @click="load()"
    />
    <Dropdown :options="reportActions" align="end">
      <template #trigger>
        <Button
          id="employee-commission-actions"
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
    @closed="focus('employee-commission-print')"
  />
  <PayrollSummaryColumnPicker
    v-model:open="columnPickerOpen"
    :groups="[
      { label: t('employeeCommission.columns'), columns: columnOptions },
    ]"
    :visible="visibleKeys"
    @toggle="toggleColumns"
    @closed="focus('employee-commission-actions')"
  />
  <PayrollSummaryColumnPicker
    v-model:open="kpiPickerOpen"
    :title="t('employeeCommission.selectKpis')"
    :groups="[{ label: t('saleSummary.showKpis'), columns: kpiOptions }]"
    :visible="kpiKeys"
    @toggle="toggleKpis"
    @closed="focus('employee-commission-actions')"
  />

  <div class="space-y-5 pb-8">
    <div
      v-if="mobile"
      class="flex items-center justify-between gap-3 rounded-xl border border-slate-200 bg-white p-3"
    >
      <span class="text-xs text-slate-500">{{ dateScope }}</span>
      <Button
        id="employee-commission-filter-trigger"
        variant="outline"
        size="lg"
        icon-left="lucide-sliders-horizontal"
        :label="t('saleSummary.filters')"
        aria-haspopup="dialog"
        :aria-expanded="filterSheetOpen"
        @click="filterSheetOpen = true"
      />
    </div>
    <PayrollSummaryFilters v-else v-bind="filterProps" v-on="filterEvents" />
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
        @close="filterSheetOpen = false"
      />
    </BottomSheet>
    <p v-if="dirty" class="!mt-2 text-xs text-amber-700" role="status">
      {{ t("saleSummary.pending") }}
    </p>
    <p v-if="exporting" class="text-sm text-slate-500" role="status">
      {{ t("saleSummary.exporting") }}
    </p>
    <div
      v-for="failure in failures"
      :key="failure.key"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-red-100 bg-red-50 p-4 text-sm text-red-800"
    >
      <span>{{ failure.message }}</span>
      <Button variant="outline" :disabled="busy" @click="failure.retry()">{{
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
      v-if="report && !error && tableProps"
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
        :type-options="chartTypeOptions"
        :mobile="mobile"
        :rows="chartRows"
        :interval="report.interval"
        :title="t('employeeCommission.trend')"
        data-trigger-id="employee-commission-chart-data"
        :config="chartConfig"
        :selected-metrics="chartKeys"
        :metric-options="chartMetrics"
        :format-metric="chartValue"
        @metric="toggleChartMetric"
        @hide-metrics="hideChartMetrics"
        @closed="focus('employee-commission-chart-data')"
      />
      <SaleSummaryBreakdown
        v-model:sort-by="sortBy"
        v-model:sort-dir="sortDir"
        v-model:page-size="pageSize"
        v-bind="tableProps"
        @sort="sortColumn"
        @page="page = $event"
        @expand="tableExpanded = true"
      >
        <template #row-label="{ row, value }">
          <Button
            variant="ghost"
            size="sm"
            :disabled="busy"
            aria-haspopup="dialog"
            :aria-label="
              t('employeeCommission.detail.open', { employee: row.label })
            "
            :class="employeeButtonClass"
            @click="openEmployee(row, $event)"
            >{{ value }}</Button
          >
        </template>
      </SaleSummaryBreakdown>
    </div>
  </div>
  <ModalPanel
    v-if="tableProps"
    :open="tableExpanded"
    :title="tableProps.title"
    fullscreen
    @close="closeExpanded"
  >
    <SaleSummaryBreakdown
      expanded
      v-model:sort-by="sortBy"
      v-model:sort-dir="sortDir"
      v-model:page-size="pageSize"
      v-bind="tableProps"
      @sort="sortColumn"
      @page="page = $event"
    >
      <template #row-label="{ row, value }">
        <Button
          variant="ghost"
          size="sm"
          :disabled="busy"
          aria-haspopup="dialog"
          :aria-label="
            t('employeeCommission.detail.open', { employee: row.label })
          "
          :class="employeeButtonClass"
          @click="openEmployee(row, $event)"
          >{{ value }}</Button
        >
      </template>
    </SaleSummaryBreakdown>
  </ModalPanel>
  <EmployeeCommissionDetailDialog
    v-if="selectedEmployee"
    :employee-id="selectedEmployee.id"
    :employee-label="selectedEmployee.label"
    :filters="selectedEmployee.filters"
    @close="closeEmployee"
  />
</template>

<script setup lang="ts">
import { computed, defineAsyncComponent, nextTick, ref } from "vue";
import { useI18n } from "vue-i18n";
import { BottomSheet, Button, Dropdown, Switch } from "frappe-ui";
import { RefreshCw } from "lucide-vue-next";
import PageHeader from "../../../components/PageHeader.vue";
import ResponsiveActionButton from "../../../components/ResponsiveActionButton.vue";
import ModalPanel from "../../../components/ModalPanel.vue";
import SaleReportKpis from "../../reports/sale_reports/components/SaleReportKpis.vue";
import SaleSummaryChart from "../../reports/sale_reports/components/SaleSummaryChart.vue";
import SaleSummaryBreakdown from "../../reports/sale_reports/components/SaleSummaryBreakdown.vue";
import SaleSummaryPrintOptions from "../../reports/sale_reports/components/SaleSummaryPrintOptions.vue";
import PayrollSummaryFilters from "./components/PayrollSummaryFilters.vue";
import PayrollSummaryColumnPicker from "./components/PayrollSummaryColumnPicker.vue";
import { useEmployeeCommissionSummary } from "./composables/useEmployeeCommissionSummary";
import type {
  EmployeeCommissionFilters,
  EmployeeCommissionRow,
} from "../../../../../../shared/employeeCommissionSummary";

const { t } = useI18n();
const title = computed(() => t("employeeCommission.title"));
const EmployeeCommissionDetailDialog = defineAsyncComponent(
  () => import("./components/EmployeeCommissionDetailDialog.vue"),
);
const employeeButtonClass =
  "max-w-full !h-auto !min-h-8 !px-0 !text-start !text-teal-700 hover:underline [&>span]:!whitespace-normal";
const selectedEmployee = ref<{
  id: string;
  label: string;
  filters: EmployeeCommissionFilters;
}>();
let employeeTrigger: HTMLElement | undefined;
const {
  report,
  reportActions,
  busy,
  error,
  optionsError,
  load,
  loadOptions,
  updatedAt,
  draft,
  dirty,
  dateScope,
  branchOptions,
  validation,
  mobile,
  filterSheetOpen,
  restoreFilterFocus,
  apply,
  reset,
  preset,
  table,
  totals,
  cell,
  columnLabel,
  visibleColumns,
  sortOptions,
  sortBy,
  sortDir,
  sortColumn,
  page,
  pageSize,
  tableExpanded,
  visibleKeys,
  columnPickerOpen,
  columnOptions,
  toggleColumns,
  kpiPickerOpen,
  kpiKeys,
  kpiOptions,
  toggleKpis,
  showKpis,
  metrics,
  showChart,
  chartRows,
  chartKeys,
  chartMetrics,
  chartDataOpen,
  chartType,
  chartShowValues,
  chartTypeOptions,
  chartConfig,
  toggleChartMetric,
  hideChartMetrics,
  chartValue,
  exporting,
  exportError,
  exportExcel,
  printOpen,
  printBusy,
  printError,
  printOptions,
  printColumns,
  showPrint,
  togglePrintColumn,
  printReport,
} = useEmployeeCommissionSummary();
const filterProps = computed(() => ({
  draft,
  branchOptions: branchOptions.value,
  loading: busy.value,
  validation: validation.value,
}));
const filterEvents = { apply, reset, preset };
const failures = computed(() =>
  [
    { key: "options", message: optionsError.value, retry: loadOptions },
    { key: "report", message: error.value, retry: () => load() },
    { key: "export", message: exportError.value, retry: exportExcel },
  ].filter(({ message }) => message),
);
const tableProps = computed(
  () =>
    report.value && {
      report: table.value,
      totals: totals.value,
      columns: visibleColumns.value,
      title: t("employeeCommission.breakdown"),
      reportTitle: title.value,
      rowCountLabel: t("employeeCommission.employeeCount", {
        count: table.value.pagination.total,
      }),
      hideDimension: true,
      compact: true,
      emptyTitle: t("employeeCommission.empty"),
      expandId: "employee-commission-expand",
      highlightColumn: "commission_minor",
      loading: busy.value,
      sortOptions: sortOptions.value,
      columnLabel,
      cell,
    },
);
function focus(id: string) {
  document.getElementById(id)?.focus();
}
async function closeExpanded() {
  tableExpanded.value = false;
  await nextTick();
  focus("employee-commission-expand");
}
function openEmployee(row: EmployeeCommissionRow, event: Event) {
  if (!report.value || busy.value) return;
  employeeTrigger =
    event.currentTarget instanceof HTMLElement
      ? event.currentTarget
      : undefined;
  selectedEmployee.value = {
    id: row.id,
    label: cell(row, "label"),
    filters: { ...report.value.filters },
  };
}
async function closeEmployee() {
  selectedEmployee.value = undefined;
  await nextTick();
  if (employeeTrigger?.isConnected) employeeTrigger.focus();
  employeeTrigger = undefined;
}
</script>
