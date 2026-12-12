<template>
  <PageHeader :title="reportTitle">
    <Button
      id="sale-summary-print-trigger"
      variant="outline"
      size="lg"
      icon="lucide-printer"
      :aria-label="t('saleSummary.print.action')"
      :title="t('saleSummary.print.action')"
      aria-haspopup="dialog"
      :aria-expanded="printOpen"
      :disabled="!report || loading || !!error || groupChangePending"
      @click="showPrint"
    />
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      :label="t('saleSummary.refresh')"
      variant="outline"
      size="lg"
      :loading="loading"
      :title="t('saleSummary.refresh')"
      @click="load(report?.pagination.page || 1)"
    />
    <Dropdown :options="reportActions" align="end">
      <template #trigger>
        <Button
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
  <div class="sale-summary space-y-5 pb-8">
    <p v-if="exporting" role="status" class="text-sm text-slate-500">
      {{ t("saleSummary.exporting") }}
    </p>
    <div
      v-if="exportError"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-2 rounded-lg bg-red-50 p-3 text-sm text-red-700"
    >
      <span>{{ exportError }}</span><Button
        variant="outline"
        @click="exportExcel"
        >{{ t("saleSummary.retry") }}</Button
      >
    </div>
    <div
      v-if="viewOptions.length"
      class="flex flex-wrap items-center gap-2"
      role="group"
      :aria-label="t('saleReports.reportView')"
    >
      <span class="text-sm font-medium text-slate-500"
        >{{ t("saleReports.reportView") }}:</span
      >
      <Button
        v-for="option in viewOptions"
        :key="option.value"
        :variant="view === option.value ? 'solid' : 'outline'"
        :theme="view === option.value ? 'green' : 'gray'"
        class="!rounded-full px-4"
        :aria-pressed="view === option.value"
        @click="view = option.value"
        >{{ option.label }}</Button
      >
    </div>
    <div
      v-if="groupOptions.length > 1 || kind === 'top-sale'"
      class="flex min-w-0 flex-wrap items-center gap-3"
    >
      <Select
        v-if="mobileFilters"
        v-model="groupBy"
        :placeholder="groupByLabel"
        :aria-label="groupByLabel"
        :options="groupOptions"
        size="lg"
        variant="outline"
        class="w-full sm:w-auto sm:min-w-48"
      >
        <template #prefix
          ><span class="text-ink-gray-5">{{ groupByLabel }}:</span></template
        >
      </Select>
      <template v-else>
        <span class="shrink-0 text-sm font-medium text-slate-500"
          >{{ groupByLabel }}:</span
        >
        <div
          class="flex flex-wrap gap-2"
          role="group"
          :aria-label="groupByLabel"
        >
          <Button
            v-for="option in groupOptions"
            :key="option.value"
            :variant="groupBy === option.value ? 'solid' : 'outline'"
            :theme="groupBy === option.value ? 'green' : 'gray'"
            size="md"
            class="!rounded-full px-4"
            :aria-pressed="groupBy === option.value"
            @click="groupBy = option.value"
            >{{ option.label }}</Button
          >
        </div>
      </template>
      <Select
        v-if="kind === 'top-sale' && view !== 'no_sales'"
        v-model="topLimit"
        :options="topLimitOptions"
        :aria-label="t('saleReports.topLimitLabel')"
        size="lg"
        variant="outline"
        class="min-w-28"
      />
    </div>
    <p
      v-if="groupChangePending"
      role="status"
      class="!mt-2 text-xs text-slate-500"
    >
      {{ t("saleSummary.switchingView") }}
    </p>
    <div
      v-if="mobileFilters"
      class="flex items-center justify-between gap-3 rounded-xl border border-slate-200 bg-white p-3"
    >
      <span class="text-xs text-slate-500">{{ dateScope }}</span>
      <Button
        id="sale-summary-filter-trigger"
        variant="outline"
        size="lg"
        aria-haspopup="dialog"
        :aria-expanded="filterSheetOpen"
        @click="filterSheetOpen = true"
        ><template #prefix><SlidersHorizontal :size="16" /></template
        >{{ t("saleSummary.filters") }}</Button
      >
    </div>
    <SaleSummaryFilters
      v-else
      :draft="draft"
      :choices="choices"
      :advanced-count="advancedCount"
      :advanced-select-fields="advancedSelectFields"
      :basic-select-fields="basicSelectFields"
      :loading="loading"
      :validation="validation"
      @advanced="openAdvancedSearch"
      @apply="apply"
      @reset="reset"
      @preset="preset"
    />
    <BottomSheet
      v-if="mobileFilters"
      v-model:open="filterSheetOpen"
      :title="t('saleSummary.filters')"
      @after-leave="restoreFilterFocus"
    >
      <SaleSummaryFilters
        sheet
        :draft="draft"
        :choices="choices"
        :advanced-count="advancedCount"
        :advanced-select-fields="advancedSelectFields"
        :basic-select-fields="basicSelectFields"
        :loading="loading"
        :validation="validation"
        @advanced="openAdvancedSearch"
        @apply="apply"
        @reset="reset"
        @preset="preset"
        @close="filterSheetOpen = false"
      />
    </BottomSheet>
    <Dialog
      v-model:open="advancedOpen"
      :title="t('saleSummary.advanced')"
      size="2xl"
      @after-leave="restoreAdvancedFocus"
    >
      <SaleSummaryFilters
        modal
        :draft="draft"
        :choices="choices"
        :advanced-count="advancedCount"
        :advanced-select-fields="advancedSelectFields"
        :basic-select-fields="basicSelectFields"
        :loading="loading"
        :validation="validation"
        @apply="apply"
        @reset="reset"
        @preset="preset"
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
      <span>{{ optionsError }}</span><Button
        variant="outline"
        @click="loadOptions"
        >{{ t("saleSummary.retry") }}</Button
      >
    </div>
    <div
      v-if="error"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-red-100 bg-red-50 p-4 text-sm text-red-800"
    >
      <span>{{ error }}</span><Button variant="outline" @click="load()">{{
        t("saleSummary.retry")
      }}</Button>
    </div>
    <div
      v-if="loading"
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
      :aria-busy="loading"
      :class="{ 'pointer-events-none opacity-50': loading }"
    >
      <div
        class="flex flex-wrap items-center justify-between gap-2 text-xs text-slate-500"
      >
        <span class="font-medium">{{ dateScope }}</span><span>{{
          t("saleSummary.updated", { time: updatedAt })
        }}</span>
      </div>
      <SaleReportKpis v-if="showKpis" :metrics="metrics" />

      <SaleSummaryChart
        v-if="showChart && report.meta.view !== 'no_sales'"
        v-model:chart-type="chartType"
        v-model:show-values="chartShowValues"
        :type-options="chartTypeOptions"
        v-model:show-data="chartDataOpen"
        :mobile="mobileFilters"
        :rows="chartRows"
        :interval="chartInterval"
        :period-label="
          ['top-sale', 'payment-type-breakdown'].includes(kind)
            ? columnLabel('label')
            : undefined
        "
        :title="trendTitle"
        :config="chartConfig"
        :selected-metrics="chartMetrics"
        :metric-options="chartMetricOptions"
        :format-metric="chartMetricValue"
        @metric="toggleChartMetric"
        @hide-metrics="hideChartMetrics"
        @closed="restoreChartFocus"
      />

      <SaleSummaryBreakdown
        v-model:sort-by="sortBy"
        v-model:sort-dir="sortDir"
        v-model:page-size="pageSize"
        :report="report"
        :totals="tableTotals"
        :columns="visibleColumns"
        :bill-links="kind === 'sale-transaction'"
        :title="detailTitle"
        :help="detailHelp"
        :report-title="reportTitle"
        :loading="loading"
        :sort-options="sortOptions"
        :column-label="columnLabel"
        :cell="tableCell"
        @sort="sortColumn"
        @page="load"
        @expand="tableExpanded = true"
        @sale="openSaleDetail"
      />
    </div>
  </div>
  <ModalPanel
    v-if="report"
    :open="tableExpanded"
    :title="detailTitle"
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
    <p v-if="loading" role="status" class="mb-3 text-sm text-slate-500">
      {{ t("saleSummary.loading") }}
    </p>
    <SaleSummaryBreakdown
      expanded
      v-model:sort-by="sortBy"
      v-model:sort-dir="sortDir"
      v-model:page-size="pageSize"
      :report="report"
      :totals="tableTotals"
      :columns="visibleColumns"
      :bill-links="kind === 'sale-transaction'"
      :title="detailTitle"
      :help="detailHelp"
      :report-title="reportTitle"
      :loading="loading"
      :sort-options="sortOptions"
      :column-label="columnLabel"
      :cell="tableCell"
      @sort="sortColumn"
      @page="load"
      @sale="openSaleDetail"
    />
  </ModalPanel>
  <ComSaleDetail
    v-if="selectedSaleId"
    :sale-id="selectedSaleId"
    @close="closeSaleDetail"
    @select="openSaleDetail"
  />
</template>

<script setup lang="ts">
import ResponsiveActionButton from "../../../../components/ResponsiveActionButton.vue";
import SaleReportKpis from "./SaleReportKpis.vue";
import { computed, defineAsyncComponent } from "vue";
import {
  BottomSheet,
  Button,
  Dialog,
  Dropdown,
  Select,
  Switch,
} from "frappe-ui";
import { RefreshCw, SlidersHorizontal } from "lucide-vue-next";
import PageHeader from "../../../../components/PageHeader.vue";
import SaleSummaryFilters from "./SaleSummaryFilters.vue";
import SaleSummaryChart from "./SaleSummaryChart.vue";
import SaleSummaryBreakdown from "./SaleSummaryBreakdown.vue";
import SaleSummaryPrintOptions from "./SaleSummaryPrintOptions.vue";
import ModalPanel from "../../../../components/ModalPanel.vue";
import { useSaleSummaryReport } from "../composables/useSaleSummaryReport";
import type { SaleReportKind, SaleReportRow } from "../../../../../../../shared/saleReports";
import { reportTotalLabel } from "../services/saleReportPresentation";
const props = defineProps<{ kind: SaleReportKind }>();
const ComSaleDetail = defineAsyncComponent(
  () => import("../../../sales/component/ComSaleDetail.vue"),
);
const {
  reportTitle,
  detailTitle,
  detailHelp,
  trendTitle,
  exporting,
  exportError,
  exportExcel,
  reportActions,
  visibleColumns,
  showKpis,
  showChart,
  printOpen,
  printOptions,
  printColumns,
  printBusy,
  printError,
  showPrint,
  togglePrintColumn,
  printReport,
  restorePrintFocus,
  t,
  draft,
  report,
  loading,
  error,
  validation,
  optionsError,
  loadOptions,
  groupBy,
  groupChangePending,
  groupOptions,
  groupByLabel,
  topLimit,
  view,
  viewOptions,
  topLimitOptions,
  choices,
  mobileFilters,
  filterSheetOpen,
  restoreFilterFocus,
  openAdvancedSearch,
  restoreAdvancedFocus,
  advancedOpen,
  advancedCount,
  advancedSelectFields,
  basicSelectFields,
  dirty,
  dateScope,
  sortBy,
  sortDir,
  sortOptions,
  sortColumn,
  pageSize,
  apply,
  reset,
  preset,
  load,
  columnLabel,
  cell,
  metrics,
  tableExpanded,
  selectedSaleId,
  openSaleDetail,
  closeSaleDetail,
  closeExpandedTable,
  chartDataOpen,
  chartType,
  chartShowValues,
  chartTypeOptions,
  restoreChartFocus,
  chartRows,
  chartInterval,
  chartConfig,
  chartMetrics,
  chartMetricOptions,
  chartMetricValue,
  toggleChartMetric,
  hideChartMetrics,
  updatedAt,
} = useSaleSummaryReport(props.kind);
const tableTotals = computed<SaleReportRow[]>(() =>
  report.value ? [{ ...report.value.summary, id: "total", label: "" }] : [],
);
function tableCell(row: SaleReportRow, key: string) {
  return row === tableTotals.value[0] && key === "label"
    ? reportTotalLabel(t, report.value?.meta.report_kind || "sale-summary")
    : cell(row, key);
}
</script>
