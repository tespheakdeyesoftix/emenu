import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import type { DashboardComparison, DashboardReport, DashboardReviewKind, DashboardSummary } from '../../../../../../shared/posDashboard';
import { ControlRequestError, useAdminStore } from '../../../stores/admin';
import { formatPosAmount, normalizeCurrency } from '../../../utils/currency';
import { formatBusinessDate } from '../../../utils/salesTable';
import { exportSalesDashboard } from '../utils/salesDashboardExport';
import { useOverviewPrint } from './useOverviewPrint';
import { dashboardPrintDocument } from '../utils/overviewPrintDocument';
import { captureSaleSummaryChart } from '../../reports/sale_reports/services/printSaleSummaryDocument';
 


// Page-scoped state: requests, filters, metrics and preferences are disposed with the view.
export function useSalesDashboard() {
  const { t, locale } = useI18n(); const store = useAdminStore(); const route = useRoute(); const router = useRouter();
  const canViewSales = computed(() => store.canAccessPage('salesList'));
  const report = ref<DashboardReport>(); const error = ref(''); const validationError = ref(''); const loading = ref(false);
  const presets = ['month', 'today', 'yesterday', 'week'] as const;
  const reviewKinds: DashboardReviewKind[] = ['reversals', 'cancelled', 'voids', 'complimentary', 'overrides', 'reopened', 'cash', 'variance', 'merged'];
  const from = ref(''), to = ref(''), branch = ref(''), profile = ref(''), comparison = ref<DashboardComparison>('previous');
  const filterSheetOpen = ref(false), sheetError = ref('');
  const draft = ref({ from: '', to: '', branch: '', profile: '', comparison: 'previous' as DashboardComparison });
  const presetOptions = computed(() => [...presets, 'custom'].map(value => ({ label: t('salesDashboard.' + value), value })));
  const advancedFilterCount = computed(() => Number(Boolean(report.value?.meta.branch_id)) + Number(Boolean(report.value?.meta.profile_id)) + Number(Boolean(report.value && report.value.meta.comparison !== 'previous')));
  const pageActions = computed(() => [
    { label: t('salesDashboard.settings'), icon: 'lucide-settings-2', onClick: openSettings },
    { label: t('salesDashboard.export'), icon: 'lucide-download', disabled: !report.value || loading.value, onClick: exportCsv },
  ]);
  const sectionLabels = { kpis: 'kpis', trend: 'dailyRevenue', summary: 'salesSummary', live: 'live', saleTypes: 'saleTypes', payments: 'payments', topProducts: 'topProducts', mix: 'mix', branches: 'branches', cashiers: 'cashiers', delivery: 'delivery', controls: 'controls', recent: 'recent' } as const;
  type SectionKey = keyof typeof sectionLabels;
  const sectionKeys = Object.keys(sectionLabels) as SectionKey[];
  const defaultSections = () => Object.fromEntries(sectionKeys.map(key => [key, true])) as Record<SectionKey, boolean>;
  const sections = ref(defaultSections()), draftSections = ref(defaultSections());
  const hasRankingSections = computed(() => (['saleTypes', 'payments', 'topProducts', 'mix', 'branches', 'cashiers', 'delivery'] as SectionKey[]).some(key => sections.value[key]));
  const settingsOpen = ref(false), settingsError = ref('');
  const sectionStorageKey = computed(() => 'sales-dashboard-sections-v1:' + store.business.id + ':' + store.user.id);
  watch(sectionStorageKey, key => {
    const next = defaultSections();
    try {
      const saved = JSON.parse(localStorage.getItem(key) || 'null');
      for (const section of sectionKeys) if (typeof saved?.[section] === 'boolean') next[section] = saved[section];
    } catch { /* Use defaults when browser storage is unavailable or invalid. */ }
    sections.value = next; settingsOpen.value = false;
  }, { immediate: true });
  function openSettings() { draftSections.value = { ...sections.value }; settingsError.value = ''; settingsOpen.value = true; }
  function saveSettings() {
    try { localStorage.setItem(sectionStorageKey.value, JSON.stringify(draftSections.value)); }
    catch { settingsError.value = t('salesDashboard.settingsSaveFailed'); return; }
    sections.value = { ...draftSections.value }; settingsOpen.value = false;
  }
  const trendMetric = ref('net'), productSort = ref('revenue'), groupBy = ref('categories');
  const chartDataOpen = ref(false);
  async function closeChartData() { chartDataOpen.value = false; await nextTick(); document.getElementById('dashboard-chart-data-button')?.focus(); }
  const selectedSale = ref(''); const selectedReview = ref<DashboardReviewKind | null>(null);
  const observedAt = ref(Date.now());
  let controller: AbortController | undefined; let refreshTimer: ReturnType<typeof setInterval> | undefined;
  const currency = computed(() => report.value?.meta.currency || normalizeCurrency(store.business.currency));
  const branchOptions = computed(() => [{ label: t('salesDashboard.allBranches'), value: '' }, ...(report.value?.options.branches || []).map(row => ({ label: row.name, value: row.id }))]);
  const profileOptions = computed(() => [{ label: t('salesDashboard.allRegisters'), value: '' }, ...(report.value?.options.profiles || []).filter(row => !branch.value || row.branch_id === branch.value).map(row => ({ label: row.name, value: row.id }))]);
  const draftProfileOptions = computed(() => [{ label: t('salesDashboard.allRegisters'), value: '' }, ...(report.value?.options.profiles || []).filter(row => !draft.value.branch || row.branch_id === draft.value.branch).map(row => ({ label: row.name, value: row.id }))]);
  // Option lists include an "All" entry; it is not an additional branch/register.
  const showBranchFilter = computed(() => branchOptions.value.length > 2);
  const showProfileFilter = computed(() => profileOptions.value.length > 2);
  const showDraftProfileFilter = computed(() => draftProfileOptions.value.length > 2);
  const comparisonOptions = computed(() => [{ label: t('salesDashboard.previous'), value: 'previous' }, { label: t('salesDashboard.lastWeek'), value: 'week' }, { label: t('salesDashboard.off'), value: 'off' }]);
  const reportContext = computed(() => {
    if (!report.value) return '';
    const m = report.value.meta;
    return [m.timezone, m.previous_from ? t('salesDashboard.versus', { from: formatBusinessDate(m.previous_from), to: formatBusinessDate(m.previous_to || '') }) : '', report.value.previous && m.from <= m.today && m.to >= m.today ? t('salesDashboard.inProgress') : ''].filter(Boolean).join(' · ');
  });
  function openFilters() {
    readFilters(); sheetError.value = '';
    draft.value = { from: from.value, to: to.value, branch: branch.value, profile: profile.value, comparison: comparison.value };
    filterSheetOpen.value = true;
  }
  function restoreFilterFocus() { document.getElementById('dashboard-filter-button')?.focus(); }
  function chooseMobilePreset(value: unknown) { if (value === 'custom') openFilters(); else if (typeof value === 'string' && presets.some(preset => preset === value)) choosePreset(value); }
  async function applySheetFilters() {
    if (!validRange(draft.value.from, draft.value.to)) { sheetError.value = t('salesDashboard.rangeError'); return; }
    from.value = draft.value.from; to.value = draft.value.to; branch.value = draft.value.branch; profile.value = draft.value.profile; comparison.value = draft.value.comparison;
    await applyFilters(); filterSheetOpen.value = false;
  }
  function today() {
    const parts = new Intl.DateTimeFormat('en-CA', { timeZone: store.business.timezone || 'Asia/Phnom_Penh', year: 'numeric', month: '2-digit', day: '2-digit' }).formatToParts(new Date());
    return ['year', 'month', 'day'].map(key => parts.find(part => part.type === key)!.value).join('-');
  }
  const dateShift = (date: string, days: number) => new Date(Date.parse(date + 'T00:00:00Z') + days * 86400000).toISOString().slice(0, 10);
  function presetDates(preset: string) { const date = today(); return preset === 'yesterday' ? [dateShift(date, -1), dateShift(date, -1)] : preset === 'week' ? [dateShift(date, -6), date] : preset === 'month' ? [date.slice(0, 8) + '01', date] : [date, date]; }
  const activePreset = computed(() => presets.find(preset => { const dates = presetDates(preset); return from.value === dates[0] && to.value === dates[1]; }));
  function readFilters() {
    const text = (key: string) => typeof route.query[key] === 'string' ? route.query[key] as string : '';
    from.value = text('from') || today().slice(0, 8) + '01'; to.value = text('to') || (text('from') ? from.value : today()); branch.value = route.query.branch_id === undefined ? store.defaultBranchId : text('branch_id'); profile.value = text('profile_id'); comparison.value = (text('comparison') || 'previous') as DashboardComparison;
  }
  const appliedQuery = computed(() => { if (!report.value) return ''; const m = report.value.meta; return new URLSearchParams({ from: m.from, to: m.to, branch_id: m.branch_id, profile_id: m.profile_id, comparison: m.comparison }).toString(); });
  function validRange(start: string, end: string) {
    const days = (Date.parse(end) - Date.parse(start)) / 86400000 + 1;
    const validDate = (value: string) => /^\d{4}-\d{2}-\d{2}$/.test(value) && Number.isFinite(Date.parse(value)) && new Date(value).toISOString().slice(0, 10) === value;
    return validDate(start) && validDate(end) && days >= 1 && days <= 366;
  }
  async function applyFilters() {
    validationError.value = '';
    if (!validRange(from.value, to.value)) { validationError.value = t('salesDashboard.rangeError'); return; }
    const query: Record<string, string> = { from: from.value, to: to.value, comparison: comparison.value, branch_id: branch.value }; if (profile.value) query.profile_id = profile.value;
    if (JSON.stringify(route.query) === JSON.stringify(query)) await load(); else await router.push({ name: 'sellingOverview', query });
  }
  function choosePreset(preset: string) { [from.value, to.value] = presetDates(preset); void applyFilters(); }
  async function load() {
    controller?.abort(); const request = new AbortController(); controller = request; loading.value = true; error.value = '';
    // Refresh the applied URL filters, not partially edited form values.
    const query = new URLSearchParams(); for (const key of ['from', 'to', 'branch_id', 'profile_id', 'comparison']) if (typeof route.query[key] === 'string') query.set(key, route.query[key] as string);
    if (!query.has('branch_id') && store.defaultBranchId) query.set('branch_id', store.defaultBranchId);
    try {
      let result: DashboardReport | undefined;
      for (let attempt = 0; attempt < 2; attempt++) {
        try { result = await store.request('/api/admin/pos/dashboard?' + query, { signal: request.signal }); break; }
        catch (cause) { if (attempt || !(cause instanceof ControlRequestError) || cause.serverCode !== 'DASHBOARD_CHANGED') throw cause; }
      }
      if (!request.signal.aborted && result) {
        if (!route.query.from && !route.query.to && (!report.value || (from.value === report.value.meta.from && to.value === report.value.meta.to))) {
          from.value = result.meta.from; to.value = result.meta.to;
        }
        report.value = result;
        observedAt.value = Date.now();
      }
    }
    catch (cause) { if (!request.signal.aborted) error.value = cause instanceof Error ? cause.message : t('selling.loadFailed'); }
    finally { if (!request.signal.aborted) loading.value = false; }
  }
  const amount = (value: number | null) => value === null ? '—' : formatPosAmount(value, currency.value);
  const number = (value: number) => new Intl.NumberFormat(locale.value, { maximumFractionDigits: 3 }).format(value);
  const time = (value: string) => new Intl.DateTimeFormat(locale.value, { timeZone: report.value?.meta.timezone || store.business.timezone || 'Asia/Phnom_Penh', month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' }).format(new Date(value));
  const kpiPalettes = [
    ['#f0fdfa', '#99f6e4', '#115e59'],
    ['#f5f3ff', '#ddd6fe', '#5b21b6'], ['#eef2ff', '#c7d2fe', '#3730a3'],
    ['#ecfdf5', '#a7f3d0', '#065f46'], ['#fffbeb', '#fde68a', '#92400e'],
    ['#fff1f2', '#fecdd3', '#9f1239'], ['#ecfeff', '#a5f3fc', '#155e75'],
  ].map(([background, border, color]) => ({ '--kpi-bg': background, '--kpi-border': border, '--kpi-ink': color }));
  type Metric = { key: keyof DashboardSummary | 'sales_revenue_minor'; label: string; help: string; value: number; old: number | null; formatted: string; count: boolean; negativeBetter: boolean; note?: string; palette: typeof kpiPalettes[number] };
  const metrics = computed<Metric[]>(() => {
    if (!report.value) return []; const s = report.value.summary, old = report.value.previous;
    const values = { ...s, sales_revenue_minor: s.net_minor + s.tax_minor };
    const previousValues = old ? { ...old, sales_revenue_minor: old.net_minor + old.tax_minor } : null;
    return ([['sales_revenue_minor', 'salesRevenue'], ['completed_count', 'bills'], ['average_minor', 'average'], ['collected_minor', 'collected'], ['discounts_minor', 'discounts'], ['refunds_minor', 'refunds'], ['guests', 'guests']] as const).map(([key, label], index) => {
      const count = key === 'completed_count' || key === 'guests';
      return { key, palette: kpiPalettes[index], label: t('salesDashboard.' + label), help: t('salesDashboard.' + label + 'Help'), value: values[key], old: previousValues?.[key] ?? null, count, formatted: count ? number(values[key]) : amount(values[key]), negativeBetter: key === 'discounts_minor' || key === 'refunds_minor', note: key === 'guests' ? t('salesDashboard.coverage', { covered: s.covered_bills, total: s.completed_count }) : key === 'discounts_minor' ? t('salesDashboard.discountRate', { percent: s.gross_minor ? (s.discounts_minor / s.gross_minor * 100).toFixed(1) : '0.0' }) : key === 'refunds_minor' ? t('salesDashboard.reversalCount', { count: s.refund_count }) : undefined };
    });
  });
  function change(metric: Metric) { if (metric.old === null || metric.old === 0) return t('salesDashboard.noComparison'); const difference = metric.value - metric.old; return t('salesDashboard.change', { amount: (difference > 0 ? '+' : '') + (metric.count ? number(difference) : amount(difference)), percent: (difference / Math.abs(metric.old) * 100).toFixed(1) }); }
  function changePercent(metric: Metric) { if (!metric.old) return ''; const difference = metric.value - metric.old; return (difference > 0 ? '+' : '') + (difference / Math.abs(metric.old) * 100).toFixed(1) + '%'; }
  function deltaClass(metric: Metric) { if (!metric.old || metric.value === metric.old || metric.key === 'collected_minor') return 'text-ink-gray-5'; return (metric.value > metric.old) !== metric.negativeBetter ? 'text-teal-700' : 'text-red-700'; }
  const summaryRows = computed(() => report.value ? ([['gross_minor', 'gross', 1], ['discounts_minor', 'discounts', -1], ['refunds_minor', 'refunds', -1], ['net_minor', 'net', 1], ['tax_minor', 'totalVat', 1], ['tips_minor', 'tips', 1], ['currency_rounding_minor', 'currencyRounding', 1], ['rounding_minor', 'rounding', 1], ['collected_minor', 'collected', 1]] as const).flatMap(([key, label, sign]) => [
    ...(key === 'tax_minor' ? (report.value!.tax_breakdown || []).map((tax, index) => ({ key: 'vat-' + index,
      label: (tax.name || t(tax.slot === null ? 'salesDashboard.unallocatedVat' : 'salesDashboard.tax') + (tax.slot && tax.slot > 1 ? ' ' + tax.slot : '')) + (tax.rate === null ? '' : ' (' + number(tax.rate) + '%)'), value: tax.amount_minor })) : []),
    { key, label: t('salesDashboard.' + label), value: report.value!.summary[key] * sign },
  ]) : []);
  const chartRows = computed(() => (report.value?.daily_trend || report.value?.trend || []).map(row => ({ label: formatBusinessDate(row.label), current: trendMetric.value === 'net' ? row.net_minor : row.count, previous: trendMetric.value === 'net' ? row.previous_minor : row.previous_count })));
  const chartSeries = computed(() => ({ current: { label: t('salesDashboard.currentPeriod'), color: '#0f766e' }, previous: { label: t('salesDashboard.comparisonPeriod'), color: '#94a3b8', dashed: true } }));
  const chartValue = (value: number) => trendMetric.value === 'net' ? amount(value) : number(value);
  const ageMinutes = (value: string) => Math.max(0, Math.floor((observedAt.value - Date.parse(value)) / 60000));
  const age = (value: string) => ageMinutes(value) < 60 ? t('salesDashboard.minutes', { count: ageMinutes(value) }) : t('salesDashboard.hours', { count: (ageMinutes(value) / 60).toFixed(1) });
  function salesRoute(extra: Record<string, string> = {}) { const m = report.value?.meta; return { name: 'salesList', query: { ...(m ? { business_date_from: m.from, business_date_to: m.to, branch_id: m.branch_id, profile_id: m.profile_id || undefined, sort_by: 'activity_at' } : {}), ...extra } }; }
  function openList(extra: Record<string, string>) { if (store.canAccessPage('salesList')) void router.push(salesRoute(extra)); }
  function exportCsv() { if (report.value) exportSalesDashboard(report.value, key => t('salesDashboard.' + key)); }
  const print = useOverviewPrint({
    triggerId:'dashboard-print-button',fallbackTriggerId:'dashboard-actions-button',available:()=>Boolean(report.value&&!loading.value&&!error.value),contextKey:()=>route.fullPath,timezone:()=>report.value?.meta.timezone||store.business.timezone||'Asia/Phnom_Penh',
    sections:()=>[{key:'header',label:t('overviewPrint.header')},{key:'filters',label:t('overviewPrint.filters')},...sectionKeys.map(key=>({key,label:t('salesDashboard.'+sectionLabels[key])})),...(report.value?.previous?[{key:'comparison',label:t('overviewPrint.comparison')}]:[]),{key:'footer',label:t('overviewPrint.footer')}],
    defaults:()=>({header:true,filters:true,footer:true,comparison:true,...sections.value}),
    async build(selected,signal,context){
      if(!report.value)throw Error(t('selling.loadFailed'));
      const data=JSON.parse(JSON.stringify(report.value)) as DashboardReport;
      const metric=trendMetric.value,format=(value:number)=>metric==='net'?formatPosAmount(value,data.meta.currency):new Intl.NumberFormat(context.locale,{maximumFractionDigits:3}).format(value);
      const keys=selected.comparison&&data.previous?['current','previous']:['current'];
      const series=JSON.parse(JSON.stringify(chartSeries.value)) as typeof chartSeries.value;
      const view={metrics:metrics.value.map(m=>({label:m.label,value:m.formatted,note:selected.comparison&&m.old!==null?change(m):undefined})),summary:[...summaryRows.value.map(r=>({label:r.label,value:formatPosAmount(r.value,data.meta.currency)})),{label:t('salesDashboard.reconciliation'),value:formatPosAmount(data.summary.conversion_rounding_minor,data.meta.currency)}],trendMetric:metric,productSort:productSort.value,groupBy:groupBy.value,reviewKinds:[...reviewKinds],chartImage:undefined as string|undefined,chartLegend:keys.map(key=>series[key as keyof typeof series])};
      if(selected.trend)view.chartImage=await captureSaleSummaryChart(JSON.parse(JSON.stringify(chartRows.value)),'line',false,{y:keys,y2:undefined,yAxis:{format},y2Axis:{format},seriesConfig:Object.fromEntries(keys.map(key=>[key,{...series[key as keyof typeof series],format}]))},signal);
      return dashboardPrintDocument(data,view,selected,context);
    },
  });
  function refreshIfVisible() { if (!document.hidden && !loading.value) void load(); }
  watch(() => store.defaultBranchId, value => { branch.value = value; profile.value = ''; void applyFilters(); });
  watch(() => route.name === "sellingOverview" ? route.query : undefined, (query) => {
    if (!query) return;
    readFilters(); chartDataOpen.value = false; selectedSale.value = ''; selectedReview.value = null; void load();
  });
  onMounted(() => { 
    readFilters(); 
    void load(); 
    refreshTimer = setInterval(refreshIfVisible, 60000); 
    document.addEventListener('visibilitychange', refreshIfVisible); 
    
  });
  onBeforeUnmount(() => { controller?.abort(); clearInterval(refreshTimer); document.removeEventListener('visibilitychange', refreshIfVisible); });

  return {
    t, print, report, error, validationError, loading, presets, reviewKinds, from, to, branch, profile, comparison,
      filterSheetOpen, sheetError, draft, presetOptions, advancedFilterCount, pageActions,
      sectionLabels, sectionKeys, defaultSections, sections, draftSections, settingsOpen, settingsError, saveSettings,
      trendMetric, productSort, groupBy, chartDataOpen, closeChartData, selectedSale, selectedReview,
      currency, branchOptions, profileOptions, draftProfileOptions, showBranchFilter, showProfileFilter, showDraftProfileFilter, comparisonOptions, reportContext,
      openFilters, restoreFilterFocus, chooseMobilePreset, applySheetFilters, activePreset, appliedQuery,
      applyFilters, choosePreset, load, amount, time, metrics, change, changePercent, deltaClass, summaryRows,
      chartRows, chartSeries, chartValue, ageMinutes, age, salesRoute, openList, canViewSales, hasRankingSections
  };
}
