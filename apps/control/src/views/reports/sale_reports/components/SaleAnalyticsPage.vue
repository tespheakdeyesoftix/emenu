<template>
  <PageHeader :title="v.t('saleAnalytics.title')">
    <Button
      id="sale-analytics-print"
      icon="lucide-printer"
      variant="outline"
      size="lg"
      :aria-label="v.t('saleSummary.print.action')"
      :disabled="!v.report || v.loading || v.pending || !!v.error"
      @click="v.showPrint"
    />
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      :label="v.t('saleSummary.refresh')"
      variant="outline"
      size="lg"
      :loading="v.loading"
      @click="v.load"
    />
    <Dropdown :options="v.actions" align="end"
      ><template #trigger
        ><Button
          icon="lucide-ellipsis"
          variant="outline"
          size="lg"
          :loading="v.outputBusy"
          :aria-label="v.t('common.moreActions')" /></template
      ><template #item-suffix="{ item }"
        ><Switch
          v-if="item.switch"
          :model-value="item.switchValue"
          :aria-label="item.label"
          @update:model-value="
            (value) => item.switch && item.onClick?.(value)
          " /></template
    ></Dropdown>
  </PageHeader>
  <div class="space-y-5 pb-8">
    <div
      class="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-slate-200 bg-white p-4"
    >
      <div class="min-w-0">
        <p class="text-xs font-medium text-slate-500">
          {{ v.t("saleAnalytics.layout") }}
        </p>
        <p class="mt-1 text-sm font-semibold">
          {{ v.axisLabel("rows") }} <span class="px-2 text-slate-400">×</span>
          {{ v.axisLabel("columns") }}
        </p>
        <p class="mt-1 text-xs text-slate-500">
          {{ v.prefs.layout.measures.map(v.measureLabel).join(" · ") }} ·
          {{ v.t("saleAnalytics." + v.prefs.layout.mode) }}
        </p>
      </div>
      <div class="flex flex-wrap gap-2">
        <Button
          icon-left="lucide-arrow-left-right"
          variant="outline"
          :disabled="v.loading"
          @click="v.swapAxes"
          >{{ v.t("saleAnalytics.swap") }}</Button><Button
          id="sale-analytics-config"
          icon-left="lucide-sliders-horizontal"
          variant="solid"
          theme="green"
          @click="v.openSettings"
          >{{ v.t("saleAnalytics.configure") }}</Button
        >
      </div>
    </div>
    <p v-if="v.pending" role="status" class="text-xs text-slate-500">
      {{ v.t("saleSummary.switchingView") }}
    </p>
    <div
      v-if="v.mobileFilters"
      class="flex items-center justify-between gap-3 rounded-xl border border-slate-200 bg-white p-3"
    >
      <span class="text-xs text-slate-500">{{ v.dateScope }}</span><Button
        id="sale-summary-filter-trigger"
        icon-left="lucide-sliders-horizontal"
        variant="outline"
        @click="v.filterSheetOpen = true"
        >{{ v.t("saleSummary.filters") }}</Button
      >
    </div>
    <SaleSummaryFilters
      v-else
      v-bind="filterProps"
      @advanced="v.openAdvancedSearch"
      @apply="v.apply"
      @reset="v.reset"
      @preset="v.preset"
    />
    <BottomSheet
      v-if="v.mobileFilters"
      v-model:open="v.filterSheetOpen"
      :title="v.t('saleSummary.filters')"
      @after-leave="v.restoreFilterFocus"
      ><SaleSummaryFilters
        sheet
        v-bind="filterProps"
        @advanced="v.openAdvancedSearch"
        @apply="v.apply"
        @reset="v.reset"
        @preset="v.preset"
        @close="v.filterSheetOpen = false"
    /></BottomSheet>
    <Dialog
      v-model:open="v.advancedOpen"
      :title="v.t('saleSummary.advanced')"
      size="2xl"
      @after-leave="v.restoreAdvancedFocus"
      ><SaleSummaryFilters
        modal
        v-bind="filterProps"
        @apply="v.apply"
        @reset="v.reset"
        @preset="v.preset"
        @close="v.advancedOpen = false"
    /></Dialog>
    <p v-if="v.dirty" role="status" class="text-xs text-amber-700">
      {{ v.t("saleSummary.pending") }}
    </p>
    <div
      v-if="v.optionsError"
      role="alert"
      class="flex items-center justify-between gap-3 rounded-xl bg-amber-50 p-4 text-sm text-amber-800"
    >
      <span>{{ v.optionsError }}</span><Button
        variant="outline"
        @click="v.loadOptions"
        >{{ v.t("saleSummary.retry") }}</Button
      >
    </div>
    <div
      v-if="v.error || v.exportError"
      role="alert"
      class="flex items-center justify-between gap-3 rounded-xl bg-red-50 p-4 text-sm text-red-800"
    >
      <span>{{ v.error || v.exportError }}</span><Button
        variant="outline"
        @click="v.error ? v.load() : v.exportExcel()"
        >{{ v.t("saleSummary.retry") }}</Button
      >
    </div>
    <p v-if="v.loading" role="status" class="text-sm text-teal-700">
      {{ v.t("saleSummary.loading") }}
    </p>
    <p v-else-if="v.outputBusy" role="status" class="text-sm text-slate-500">
      {{ v.t("saleSummary.print.preparing") }}
    </p>
    <template v-if="v.report">
      <p class="text-xs text-slate-500">
        {{ v.t("saleSummary.groups.date") }}: {{ v.dateScope }}
      </p>
      <SaleReportKpis v-if="v.prefs.showKpis" :metrics="v.kpis" />
      <SaleAnalyticsChart
        v-if="v.prefs.showChart"
        :chart="v.chart"
        :prefs="v.prefs"
        :measures="v.report.layout.measures"
        :currency="v.report.meta.currency"
        :mobile="v.mobileFilters"
        @series="v.toggleSeries"
      />
      <SalePivotTable
        v-if="!v.expanded"
        :report="v.report"
        :busy="v.loading || v.pending"
        v-on="tableEvents"
        @expand="v.expanded = true"
      />
      <ModalPanel
        :open="v.expanded"
        :title="v.t('saleAnalytics.result')"
        size="wide"
        fullscreen
        fit-viewport
        @close="v.closeExpanded"
      >
        <div
          v-if="v.error"
          role="alert"
          class="mb-3 flex items-center justify-between gap-3 rounded-xl bg-red-50 p-3 text-sm text-red-800"
        >
          <span>{{ v.error }}</span
          ><Button variant="outline" @click="v.load">{{
            v.t("saleSummary.retry")
          }}</Button>
        </div>
        <SalePivotTable
          fullscreen
          :report="v.report"
          :busy="v.loading || v.pending"
          v-on="tableEvents"
      /></ModalPanel>
    </template>
  </div>
  <component
    :is="v.mobileFilters ? BottomSheet : Dialog"
    v-model:open="v.settingsOpen"
    :title="v.t('saleAnalytics.configure')"
    v-bind="v.mobileFilters ? {} : { size: '2xl' }"
    @after-leave="restoreConfigFocus"
  >
    <div
      class="space-y-5"
      :class="{ 'max-h-[75dvh] overflow-auto px-4 pb-5': v.mobileFilters }"
      data-no-sheet-drag
    >
      <p class="text-sm text-slate-500">
        {{ v.t("saleAnalytics.configureHint") }}
      </p>
      <div class="grid gap-4 sm:grid-cols-2">
        <fieldset
          v-for="axis in ['rows', 'columns'] as const"
          :key="axis"
          class="space-y-3 rounded-xl border border-slate-200 p-4"
        >
          <legend class="px-1 text-sm font-semibold">
            {{ v.t("saleAnalytics." + axis) }}
          </legend>
          <Select
            v-for="level in [0, 1]"
            :key="level"
            :model-value="v.draftLayout[axis][level] || ''"
            :options="v.dimensionChoices(axis, level)"
            :aria-label="
              v.t('saleAnalytics.level', {
                axis: v.t('saleAnalytics.' + axis),
                level: level + 1,
              })
            "
            @update:model-value="v.setLevel(axis, level, String($event || ''))"
          />
        </fieldset>
      </div>
      <Select
        v-model="v.draftLayout.mode"
        :label="v.t('saleAnalytics.display')"
        :options="[
          { value: 'subcolumns', label: v.t('saleAnalytics.subcolumns') },
          { value: 'stacked', label: v.t('saleAnalytics.stacked') },
        ]"
      />
      <fieldset class="rounded-xl border border-slate-200 p-4">
        <legend class="px-1 text-sm font-semibold">
          {{ v.t("saleAnalytics.values") }} ({{
            v.draftLayout.measures.length
          }})
        </legend>
        <p class="mb-4 text-xs text-slate-500">
          {{
            v.t(
              v.draftLayout.mode === "subcolumns"
                ? "saleAnalytics.subcolumnsHint"
                : "saleAnalytics.stackedHint",
            )
          }}
        </p>
        <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <Checkbox
            v-for="m in pivotMeasures"
            :key="m"
            :label="v.measureLabel(m)"
            :model-value="v.draftLayout.measures.includes(m)"
            @update:model-value="v.toggleMeasure(m, Boolean($event))"
          />
        </div>
      </fieldset>
      <div class="flex flex-wrap gap-5">
        <Switch
          v-model="v.draftLayout.rowTotals"
          :label="v.t('saleAnalytics.rowTotal')"
        /><Switch
          v-model="v.draftLayout.columnTotals"
          :label="v.t('saleAnalytics.columnTotal')"
        />
      </div>
      <p
        v-if="v.layoutError"
        role="alert"
        class="rounded-lg bg-amber-50 p-3 text-sm text-amber-800"
      >
        {{ v.layoutError }}
      </p>
      <div class="flex justify-end gap-2">
        <Button variant="outline" @click="v.settingsOpen = false">{{
          v.t("common.cancel")
        }}</Button><Button
          variant="solid"
          theme="green"
          :disabled="!!v.layoutError"
          @click="v.applyLayout"
          >{{ v.t("saleAnalytics.apply") }}</Button
        >
      </div>
    </div>
  </component>
  <SaleSummaryPrintOptions
    v-model:open="v.printOpen"
    :options="v.printOptions"
    :columns="v.printColumns"
    :busy="v.printBusy"
    :error="v.printError"
    @column="v.togglePrintColumn"
    @print="v.printReport"
    @closed="v.restorePrintFocus"
    ><Select
      v-model="v.printScope"
      class="mt-5"
      :label="v.t('saleAnalytics.printColumns')"
      :options="[
        { value: 'all', label: v.t('saleAnalytics.allColumns') },
        { value: 'window', label: v.t('saleAnalytics.currentColumns') },
      ]"
      :disabled="v.printBusy"
  /></SaleSummaryPrintOptions>
</template>
<script setup lang="ts">
import ResponsiveActionButton from "../../../../components/ResponsiveActionButton.vue";
import SaleReportKpis from "./SaleReportKpis.vue";
import { computed, reactive } from "vue";
import {
  BottomSheet,
  Button,
  Checkbox,
  Dialog,
  Dropdown,
  Select,
  Switch,
} from "frappe-ui";
import PageHeader from "../../../../components/PageHeader.vue";
import ModalPanel from "../../../../components/ModalPanel.vue";
import { pivotMeasures } from "../../../../../../../shared/saleAnalytics";
import { useSaleAnalytics } from "../composables/useSaleAnalytics";
import SaleSummaryFilters from "./SaleSummaryFilters.vue";
import SaleSummaryPrintOptions from "./SaleSummaryPrintOptions.vue";
import SalePivotTable from "./SalePivotTable.vue";
import SaleAnalyticsChart from "./SaleAnalyticsChart.vue";
const v = reactive(useSaleAnalytics());
const filterProps = computed(() => ({
  draft: v.draft,
  choices: v.choices,
  advancedCount: v.advancedCount,
  advancedSelectFields: v.advancedSelectFields,
  basicSelectFields: v.basicSelectFields,
  loading: v.loading,
  validation: v.validation,
}));
const tableEvents = {
  toggle: v.toggleGroup,
  expandAll: v.expandAll,
  page: v.page,
  resize: v.resize,
  sortCell: v.sortCell,
  sortLabel: v.sortLabel,
  sort: v.changeSort,
};
const restoreConfigFocus = () =>
  document.getElementById("sale-analytics-config")?.focus();
</script>
