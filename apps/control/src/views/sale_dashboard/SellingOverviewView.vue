<template>
  <PageHeader :title="t('salesDashboard.title')">
    <Button id="dashboard-print-button" variant="outline" size="lg" icon="lucide-printer" :aria-label="t('saleSummary.print.action')" :title="t('saleSummary.print.action')" aria-haspopup="dialog" :aria-expanded="print.optionsOpen||print.previewOpen" :disabled="!report||loading||!!error" @click="print.openOptions"  class="hidden md:inline-flex" />
    <Tooltip :text="report ? t('salesDashboard.updated', { time: time(report.meta.generated_at) }) + ' · ' + t('salesDashboard.autoRefresh') : t('salesDashboard.refresh')"><Button variant="ghost" size="lg" :loading="loading" :aria-label="t('salesDashboard.refresh')" @click="load"><template #prefix><RefreshCw :size="16" /></template></Button></Tooltip>
    <Button v-if="canViewSales" variant="solid" size="lg" :route="salesRoute()"  class="hidden md:inline-flex" ><template #prefix><ReceiptText :size="16" /></template>{{ t('nav.salesList') }}</Button>
    <Dropdown :options="headerActions" align="end"><Button id="dashboard-actions-button" variant="ghost" size="lg" icon="lucide-ellipsis" :aria-label="t('common.moreActions')" /></Dropdown>
  </PageHeader>
  
  <div class="space-y-5 pb-8">
    <div class="flex items-center gap-2 md:hidden">
      <Select class="min-w-0 flex-1" size="lg" variant="outline" :model-value="activePreset || 'custom'" :options="presetOptions" :aria-label="t('salesDashboard.businessDate')" @update:model-value="chooseMobilePreset" />
      <Button id="dashboard-filter-button" size="lg" :variant="advancedFilterCount ? 'solid' : 'outline'" icon-left="lucide-list-filter" aria-haspopup="dialog" :aria-expanded="filterSheetOpen" @click="openFilters">{{ t('salesDashboard.filters') }}<span v-if="advancedFilterCount" class="ml-1">({{ advancedFilterCount }})</span></Button>
    </div>
    <form class="card hidden p-4 md:block sm:p-5" @submit.prevent="applyFilters">
      <div class="flex flex-wrap items-center justify-between gap-3">
        <div class="flex flex-wrap gap-1 rounded-lg bg-surface-gray-1 p-1" :aria-label="t('salesDashboard.businessDate')">
          <button v-for="preset in presets" :key="preset" type="button" :aria-pressed="activePreset === preset" class="rounded-md px-3 py-2 text-sm font-medium" :class="activePreset === preset ? 'bg-white text-ink-gray-9 shadow-sm ring-1 ring-black/5' : 'text-ink-gray-5 hover:bg-white/70'" @click="choosePreset(preset)">{{ t('salesDashboard.' + preset) }}</button>
        </div>
      </div>
      <div class="mt-4 grid grid-cols-1 items-end gap-3 sm:grid-cols-2" :class="showBranchFilter && showProfileFilter ? 'xl:grid-cols-[1fr_1fr_1.1fr_1.1fr_1.2fr_auto]' : showBranchFilter || showProfileFilter ? 'xl:grid-cols-[1fr_1fr_1.1fr_1.2fr_auto]' : 'xl:grid-cols-[1fr_1fr_1.2fr_auto]'">
        <DateFilter v-model="from" :label="t('salesDashboard.from')" /><DateFilter v-model="to" :label="t('salesDashboard.to')" />
        <label v-if="showBranchFilter" class="grid gap-1.5 text-sm text-ink-gray-6"><span>{{ t('salesDashboard.branch') }}</span><Select v-model="branch" size="lg" variant="outline" :options="branchOptions" @update:model-value="profile = ''" /></label>
        <label v-if="showProfileFilter" class="grid gap-1.5 text-sm text-ink-gray-6"><span>{{ t('salesDashboard.register') }}</span><Select v-model="profile" size="lg" variant="outline" :options="profileOptions" /></label>
        <label class="grid gap-1.5 text-sm text-ink-gray-6"><span>{{ t('salesDashboard.comparison') }}</span><Select v-model="comparison" size="lg" variant="outline" :options="comparisonOptions" /></label>
        <Button variant="solid" size="lg" type="submit" :loading="loading">{{ t('salesDashboard.apply') }}</Button>
      </div>
      <p v-if="validationError" role="alert" class="mb-0 mt-3 text-sm text-red-700">{{ validationError }}</p>
    </form>
    <div v-if="error" role="alert" class="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-amber-200 bg-amber-50 p-4">
      <div class="text-sm text-amber-900"><p class="m-0 font-medium">{{ report ? t('salesDashboard.stale') : t('selling.loadFailed') }}</p><p class="mb-0 mt-1">{{ error }}</p></div><Button variant="subtle" @click="load">{{ t('salesDashboard.retry') }}</Button>
    </div>
    <div v-if="loading && !report" role="status" :aria-label="t('common.loading')" class="space-y-5"><div class="grid grid-cols-2 gap-3 xl:grid-cols-4"><div v-for="index in 7" :key="index" class="card h-36 animate-pulse bg-surface-gray-1" :class="{ 'col-span-2': index === 1 }" /></div><div class="card h-80 animate-pulse bg-surface-gray-1" /></div>
    <template v-if="report">
      <div class="flex flex-wrap items-center justify-between gap-2 text-sm text-ink-gray-5">
        <div class="flex min-w-0 flex-wrap items-center gap-2"><span class="font-medium text-ink-gray-7">{{ formatBusinessDate(report.meta.from) }}<template v-if="report.meta.from !== report.meta.to"> – {{ formatBusinessDate(report.meta.to) }}</template></span><Tooltip :text="t('salesDashboard.fxHelp')"><button type="button" class="rounded bg-surface-gray-2 px-1.5 py-1 text-xs" :aria-label="t('salesDashboard.currency', { currency })">{{ currency }}</button></Tooltip></div>
        <div class="flex items-center gap-1"><Tooltip :text="reportContext"><button type="button" class="inline-flex p-2" :aria-label="reportContext"><Info :size="15" /></button></Tooltip></div>
      </div>
      <Alert v-if="report.meta.incomplete_sales" theme="amber" :title="t('salesDashboard.incomplete', { count: report.meta.incomplete_sales })" />
      <section v-if="sections.kpis" class="grid grid-cols-2 gap-3 xl:grid-cols-4" :aria-label="t('salesDashboard.salesSummary')">
        <article v-for="metric in metrics" :key="metric.key" class="card dashboard-kpi min-w-0 p-3 sm:p-5" :class="{ 'col-span-2': metric.key === 'sales_revenue_minor' }" :style="metric.palette">
          <div class="flex items-start justify-between gap-1"><h2 class="m-0 text-sm font-medium">{{ metric.label }}</h2><Tooltip :text="[metric.help, metric.note].filter(Boolean).join(' ')"><button type="button" :aria-label="[metric.help, metric.note].filter(Boolean).join(' ')" class="shrink-0 opacity-70"><Info :size="14" /></button></Tooltip></div>
          <p class="mb-0 mt-3 break-words text-xl font-semibold leading-tight tracking-tight tabular-nums sm:text-[1.65rem]">{{ metric.formatted }}</p>
          <Tooltip v-if="metric.old" :text="change(metric) + ' · ' + reportContext"><p tabindex="0" class="mb-0 mt-2 w-fit text-xs tabular-nums sm:text-sm" :class="deltaClass(metric)">{{ changePercent(metric) }}</p></Tooltip>
        </article>
      </section>
      <div v-if="!report.summary.completed_count && !report.summary.refund_count" class="flex items-center gap-3 rounded-xl border border-black/5 bg-white px-5 py-4"><ReceiptText :size="20" class="shrink-0 text-ink-gray-4" /><p class="m-0 text-sm text-ink-gray-6">{{ t('salesDashboard.empty') }}</p></div>
      <section v-if="sections.trend || sections.summary" class="grid gap-5" :class="sections.trend && sections.summary ? 'xl:grid-cols-[minmax(0,1.8fr)_minmax(0,1fr)]' : 'grid-cols-1'">
        <article v-if="sections.trend" class="card min-w-0 overflow-hidden p-5">
          <div class="mb-4 flex flex-wrap items-start justify-between gap-3"><div class="flex items-center gap-2"><h2 class="m-0 text-base font-semibold">{{ t(trendMetric === 'net' ? 'salesDashboard.dailyRevenue' : 'salesDashboard.dailyBills') }}</h2><Tooltip :text="t('salesDashboard.dailyRevenueHelp', { timezone: report.meta.timezone })"><button type="button" :aria-label="t('salesDashboard.dailyRevenueHelp', { timezone: report.meta.timezone })" class="text-ink-gray-5"><Info :size="15" /></button></Tooltip></div><div class="ml-auto flex flex-wrap items-center justify-end gap-2"><Select v-model="trendMetric" size="sm" variant="outline" :aria-label="t('salesDashboard.trend')" :options="[{ label: t('salesDashboard.net'), value: 'net' }, { label: t('salesDashboard.bills'), value: 'bills' }]" /><Button id="dashboard-chart-data-button" variant="subtle" size="sm" icon-left="lucide-table-2" aria-haspopup="dialog" :aria-expanded="chartDataOpen" @click="chartDataOpen = true">{{ t('salesDashboard.viewData') }}</Button></div></div>
          <div class="h-72"><LineChart :data="chartRows" x="label" :y="report.previous ? ['current', 'previous'] : 'current'" :series-config="chartSeries" :y-axis="{ format: chartValue }" :x-axis="{ type: 'category' }" :show-data-points="chartRows.length < 3" :smooth="false" /></div>
          <p v-if="!report.daily_trend && report.meta.unknown_hours" class="mb-0 mt-2 text-sm text-amber-800">{{ t('salesDashboard.unknownHours', { count: report.meta.unknown_hours }) }}</p>
        </article>
        <article v-if="sections.summary" class="card p-5"><h2 class="m-0 text-base font-semibold">{{ t('salesDashboard.salesSummary') }}</h2><dl class="mt-5 space-y-3 text-sm"><div v-for="row in summaryRows" :key="row.key" class="flex items-start justify-between gap-3" :class="{ 'border-y border-black/10 py-4 text-base font-semibold text-teal-900': row.key === 'net_minor', 'border-t border-black/10 pt-3 font-semibold': row.key === 'collected_minor' || row.key === 'tax_minor' }"><dt>{{ row.label }}</dt><dd class="m-0 whitespace-nowrap tabular-nums">{{ amount(row.value) }}</dd></div></dl><Tooltip :text="t('salesDashboard.reconciliationHelp')"><div tabindex="0" class="mt-4 flex items-start justify-between gap-3 rounded-lg bg-surface-gray-1 p-3 text-sm text-ink-gray-5"><span>{{ t('salesDashboard.reconciliation') }} <Info :size="12" class="inline" /></span><span class="shrink-0 tabular-nums">{{ amount(report.summary.conversion_rounding_minor) }}</span></div></Tooltip></article>
      </section>
      <section v-if="sections.live" class="rounded-2xl border border-teal-900/10 bg-teal-50/30 p-4 sm:p-5">
        <div class="mb-4 flex flex-wrap items-center gap-3"><h2 class="m-0 text-lg font-semibold">{{ t('salesDashboard.live') }}</h2><Badge theme="green" :label="t('salesDashboard.liveNow')" /><Tooltip :text="t('salesDashboard.liveHelp')"><button type="button" :aria-label="t('salesDashboard.liveHelp')" class="text-ink-gray-5"><Info :size="15" /></button></Tooltip></div>
        <Alert v-if="report.live.incomplete_sales" theme="amber" :title="t('salesDashboard.incomplete', { count: report.live.incomplete_sales })" class="mb-4" />
        <div class="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <div class="rounded-xl border border-black/5 bg-white p-4"><p class="m-0 text-sm text-ink-gray-5">{{ t('salesDashboard.openBills') }}</p><p class="mb-0 mt-2 text-2xl font-semibold">{{ report.live.open_count }}</p><div class="mt-3 flex flex-wrap gap-2"><span v-for="row in report.live.statuses" :key="row.status" class="rounded-md bg-surface-gray-1 px-2 py-1 text-sm" :title="amount(row.amount_minor)">{{ t('selling.statuses.' + row.status) }} {{ row.count }}</span></div></div>
          <div class="rounded-xl border border-black/5 bg-white p-4"><p class="m-0 text-sm text-ink-gray-5">{{ t('salesDashboard.outstanding') }}</p><p class="mb-0 mt-2 text-2xl font-semibold">{{ amount(report.live.outstanding_minor) }}</p></div>
          <div class="rounded-xl border border-black/5 bg-white p-4"><p class="m-0 text-sm text-ink-gray-5">{{ t('salesDashboard.occupied') }}</p><p class="mb-0 mt-2 text-2xl font-semibold">{{ report.live.occupied_tables }}<span class="text-lg font-normal text-ink-gray-4"> / {{ report.live.total_tables }}</span></p></div>
          <div class="rounded-xl border border-black/5 bg-white p-4"><p class="m-0 text-sm text-ink-gray-5">{{ t('salesDashboard.activeShifts') }}</p><p class="mb-0 mt-2 text-2xl font-semibold">{{ report.live.shifts.length }}</p></div>
        </div>
        <div class="mt-4 grid gap-4 xl:grid-cols-2">
          <section class="min-w-0 rounded-xl border border-black/5 bg-white p-4"><h3 class="m-0 text-sm font-semibold">{{ t('salesDashboard.oldest') }}</h3><div v-if="report.live.oldest.length" class="mt-3 max-h-72 divide-y divide-black/5 overflow-y-auto"><button v-for="bill in report.live.oldest" :key="bill.id" type="button" class="flex w-full items-center justify-between gap-3 py-3 text-left text-sm hover:bg-surface-gray-1" @click="selectedSale = bill.id"><div class="min-w-0"><p class="m-0 truncate font-medium">{{ bill.table_label || bill.customer_name }} <span class="ml-1 font-normal text-ink-gray-5">{{ saleReferenceLabel(bill) }}</span></p><p class="mb-0 mt-1 truncate text-ink-gray-5">{{ bill.branch_name }} · {{ bill.profile_name }} · {{ t('selling.statuses.' + bill.status) }}</p></div><div class="shrink-0 text-right"><p class="m-0 font-semibold">{{ amount(bill.reporting_minor) }}</p><p class="mb-0 mt-1" :class="ageMinutes(bill.created_at) > 60 ? 'text-amber-700' : 'text-ink-gray-5'" :title="ageMinutes(bill.created_at) > 60 ? t('salesDashboard.oldBill') : ''">{{ age(bill.created_at) }}</p></div></button></div><p v-else class="my-7 text-center text-sm text-ink-gray-5">{{ t('salesDashboard.noRows') }}</p></section>
          <section class="min-w-0 rounded-xl border border-black/5 bg-white p-4"><h3 class="m-0 text-sm font-semibold">{{ t('salesDashboard.activeShifts') }}</h3><div v-if="report.live.shifts.length" class="mt-3 max-h-72 divide-y divide-black/5 overflow-y-auto"><div v-for="shift in report.live.shifts" :key="shift.id" class="flex justify-between gap-3 py-3 text-sm"><div class="min-w-0"><p class="m-0 truncate font-medium">{{ shift.profile_name }} · {{ shift.cashier || t('salesDashboard.unknown') }}</p><p class="mb-0 mt-1 text-ink-gray-5">{{ shift.branch_name }} · {{ time(shift.opened_at) }}</p></div><span class="shrink-0" :class="ageMinutes(shift.opened_at) > 720 ? 'text-amber-700' : 'text-ink-gray-5'" :title="ageMinutes(shift.opened_at) > 720 ? t('salesDashboard.longShift') : ''">{{ age(shift.opened_at) }}</span></div></div><p v-else class="my-7 text-center text-sm text-ink-gray-5">{{ t('salesDashboard.noRows') }}</p></section>
        </div>
      </section>
      <div v-if="hasRankingSections" class="grid gap-5 xl:grid-cols-2">
        <DashboardRanking v-if="sections.saleTypes" :title="t('salesDashboard.saleTypes')" :rows="report.breakdowns.sale_types" :currency="currency" :total="report.summary.net_minor" :interactive="canViewSales" @select="row => openList({ sale_type: row.id })" />
        <DashboardRanking v-if="sections.payments" :title="t('salesDashboard.payments')" :help="t('salesDashboard.paymentHelp')" :rows="report.breakdowns.payments" :currency="currency" :total="report.summary.collected_minor" />
        <DashboardRanking v-if="sections.topProducts" :title="t('salesDashboard.topProducts')" :rows="productSort === 'revenue' ? report.breakdowns.products : report.breakdowns.products_by_quantity" :currency="currency" :total="report.summary.net_minor" mode="products"><template #actions><Select v-model="productSort" size="sm" variant="outline" :aria-label="t('salesDashboard.topProducts')" :options="[{ label: t('salesDashboard.revenue'), value: 'revenue' }, { label: t('salesDashboard.quantity'), value: 'quantity' }]" /></template></DashboardRanking>
        <DashboardRanking v-if="sections.mix" :title="t('salesDashboard.mix')" :rows="groupBy === 'categories' ? report.breakdowns.categories : report.breakdowns.revenue_groups" :currency="currency" :total="report.summary.net_minor" mode="products"><template #actions><Select v-model="groupBy" size="sm" variant="outline" :aria-label="t('salesDashboard.mix')" :options="[{ label: t('salesDashboard.categories'), value: 'categories' }, { label: t('salesDashboard.revenueGroups'), value: 'revenue_groups' }]" /></template></DashboardRanking>
        <DashboardRanking v-if="sections.branches && !report.meta.branch_id" :title="t('salesDashboard.branches')" :rows="report.breakdowns.branches" :currency="currency" :total="report.summary.net_minor" mode="performance" :interactive="canViewSales" @select="row => openList({ branch_id: row.id })" />
        <DashboardRanking v-if="sections.cashiers" :title="t('salesDashboard.cashiers')" :help="t('salesDashboard.cashierHelp')" :rows="report.breakdowns.cashiers" :currency="currency" :total="report.summary.net_minor" mode="performance" />
        <DashboardRanking v-if="sections.delivery && report.breakdowns.delivery.length" :title="t('salesDashboard.delivery')" :rows="report.breakdowns.delivery" :currency="currency" :total="report.summary.net_minor" />
      </div>
      <section v-if="sections.controls" class="card p-5"><div class="flex items-center gap-2"><ShieldCheck :size="19" class="text-ink-gray-5" /><h2 class="m-0 text-base font-semibold">{{ t('salesDashboard.controls') }}</h2><Tooltip :text="t('salesDashboard.controlsHelp')"><button type="button" :aria-label="t('salesDashboard.controlsHelp')" class="text-ink-gray-5"><Info :size="15" /></button></Tooltip></div><div class="mt-4 grid grid-cols-2 gap-3 sm:grid-cols-3 xl:grid-cols-5"><button v-for="kind in reviewKinds" :key="kind" type="button" class="rounded-xl border p-4 text-left hover:border-gray-400" :class="report.controls[kind] && !['merged', 'cash'].includes(kind) ? 'border-amber-200 bg-amber-50/40' : 'border-black/10 bg-white'" @click="selectedReview = kind"><span class="block text-sm text-ink-gray-6">{{ t('salesDashboard.reviewKinds.' + kind) }}</span><span class="mt-2 block text-2xl font-semibold">{{ report.controls[kind] }}</span></button></div></section>
      <section v-if="sections.recent" class="card overflow-hidden"><div class="flex flex-wrap items-center justify-between gap-3 border-b border-black/5 px-5 py-4"><h2 class="m-0 text-base font-semibold">{{ t('salesDashboard.recent') }}</h2><Button v-if="canViewSales" variant="ghost" :route="salesRoute()">{{ t('salesDashboard.viewAll') }}</Button></div><DashboardTransactions :rows="report.recent" :currency="currency" :timezone="report.meta.timezone" @select="selectedSale = $event" /></section>
    </template>
  </div>
  <DashboardChartData v-if="chartDataOpen && report" :title="t(trendMetric === 'net' ? 'salesDashboard.dailyRevenue' : 'salesDashboard.dailyBills')" :rows="chartRows" :comparison="Boolean(report.previous)" :format-value="chartValue" @close="closeChartData" />
  <ModalPanel :open="settingsOpen" :title="t('salesDashboard.settings')" @close="settingsOpen = false">
    <div class="space-y-4 p-5">
      <div class="flex items-center justify-between gap-3"><span class="text-sm text-ink-gray-5">{{ t('salesDashboard.showSections') }}</span><Button variant="ghost" @click="draftSections = defaultSections()">{{ t('salesDashboard.showAll') }}</Button></div>
      <div class="grid gap-4 sm:grid-cols-2"><Checkbox v-for="key in sectionKeys" :key="key" v-model="draftSections[key]" :label="t('salesDashboard.' + sectionLabels[key])" /></div>
      <p v-if="settingsError" role="alert" class="text-sm text-red-700">{{ settingsError }}</p>
    </div>
    <template #footer><div class="flex justify-end gap-2"><Button variant="outline" @click="settingsOpen = false">{{ t('common.cancel') }}</Button><Button variant="solid" @click="saveSettings">{{ t('common.save') }}</Button></div></template>
  </ModalPanel>
  <BottomSheet v-model:open="filterSheetOpen" :title="t('salesDashboard.advancedFilters')" @after-leave="restoreFilterFocus">
    <form data-no-sheet-drag class="space-y-4 px-5 pt-2 pb-[max(1.25rem,env(safe-area-inset-bottom))]" @submit.prevent="applySheetFilters">
      <div class="grid grid-cols-2 gap-3"><DateFilter v-model="draft.from" :label="t('salesDashboard.from')" /><DateFilter v-model="draft.to" :label="t('salesDashboard.to')" /></div>
      <label v-if="showBranchFilter" class="grid gap-1.5 text-sm text-ink-gray-6"><span>{{ t('salesDashboard.branch') }}</span><Select v-model="draft.branch" size="lg" variant="outline" :options="branchOptions" @update:model-value="draft.profile = ''" /></label>
      <label v-if="showDraftProfileFilter" class="grid gap-1.5 text-sm text-ink-gray-6"><span>{{ t('salesDashboard.register') }}</span><Select v-model="draft.profile" size="lg" variant="outline" :options="draftProfileOptions" /></label>
      <label class="grid gap-1.5 text-sm text-ink-gray-6"><span>{{ t('salesDashboard.comparison') }}</span><Select v-model="draft.comparison" size="lg" variant="outline" :options="comparisonOptions" /></label>
      <p v-if="sheetError" role="alert" class="m-0 text-sm text-red-700">{{ sheetError }}</p>
      <div class="grid grid-cols-2 gap-2"><Button size="lg" variant="outline" @click="filterSheetOpen = false">{{ t('common.cancel') }}</Button><Button size="lg" variant="solid" type="submit">{{ t('salesDashboard.apply') }}</Button></div>
    </form>
  </BottomSheet>
  <DashboardReviewDialog v-if="selectedReview && report && !selectedSale" :kind="selectedReview" :query="appliedQuery" :timezone="report.meta.timezone" @close="selectedReview = null" @select="selectedSale = $event" />
  <DashboardSaleDialog v-if="selectedSale && report" :id="selectedSale" :query="appliedQuery" :currency="currency" :timezone="report.meta.timezone" @close="selectedSale = ''" @select="selectedSale = $event" />
  <OverviewPrintDialogs :flow="print" />
</template>

<script setup lang="ts">
import { computed, defineAsyncComponent, onBeforeUnmount, onMounted, ref } from 'vue';
import { Alert, Badge, BottomSheet, Button, Checkbox, Dropdown, Select, Tooltip } from 'frappe-ui';
import { Info, ReceiptText, RefreshCw, ShieldCheck } from 'lucide-vue-next';
import PageHeader from '../../components/PageHeader.vue';
import OverviewPrintDialogs from './component/OverviewPrintDialogs.vue';
import ModalPanel from '../../components/ModalPanel.vue';
import DateFilter from '../../components/DateFilter.vue';
import DashboardRanking from './component/DashboardRanking.vue';
import DashboardTransactions from './component/DashboardTransactions.vue';
import DashboardSaleDialog from './component/DashboardSaleDialog.vue';
import DashboardReviewDialog from './component/DashboardReviewDialog.vue';
import DashboardChartData from './component/DashboardChartData.vue';
import { saleReferenceLabel } from '../../utils/saleReference';
import { formatBusinessDate } from '../../utils/salesTable';
import { useSalesDashboard } from './composables/useSalesDashboard';

const LineChart = defineAsyncComponent(() => import('frappe-ui/charts').then(module => module.LineChart));
const smallScreenMedia = window.matchMedia('(max-width: 767px)');
const smallScreen = ref(smallScreenMedia.matches);
const updateSmallScreen = (event: MediaQueryListEvent) => { smallScreen.value = event.matches; };
const {
  t, print, report, error, validationError, loading, presets, reviewKinds, from, to, branch, profile, comparison,
  filterSheetOpen, sheetError, draft, presetOptions, advancedFilterCount, pageActions,
  sectionLabels, sectionKeys, defaultSections, sections, draftSections, settingsOpen, settingsError, saveSettings,
  trendMetric, productSort, groupBy, chartDataOpen, closeChartData, selectedSale, selectedReview,
  currency, branchOptions, profileOptions, draftProfileOptions, showBranchFilter, showProfileFilter, showDraftProfileFilter, comparisonOptions, reportContext,
  openFilters, restoreFilterFocus, chooseMobilePreset, applySheetFilters, activePreset, appliedQuery,
  applyFilters, choosePreset, load, amount, time, metrics, change, changePercent, deltaClass, summaryRows,
  chartRows, chartSeries, chartValue, ageMinutes, age, salesRoute, openList, canViewSales, hasRankingSections
} = useSalesDashboard();
const headerActions = computed(() => [
  ...(smallScreen.value ? [{
    label: t('saleSummary.print.action'),
    icon: 'lucide-printer',
    disabled: !report.value || loading.value || !!error.value,
    onClick: print.openOptions,
  }] : []),
  ...pageActions.value,
]);
onMounted(() => smallScreenMedia.addEventListener('change', updateSmallScreen));
onBeforeUnmount(() => smallScreenMedia.removeEventListener('change', updateSmallScreen));
</script>

<style scoped>
.dashboard-kpi {
  background: var(--kpi-bg);
  border-color: var(--kpi-border);
  color: var(--kpi-ink);
}
</style>
