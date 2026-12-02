import { computed, onBeforeUnmount, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import type { DashboardCurrency, DashboardDetail } from '../../../../../../shared/posDashboard';
import { useAdminStore } from '../../../stores/admin';
import { formatPosAmount } from '../../../utils/currency';

export type DashboardSaleOptions = { id: string; query: string; currency: DashboardCurrency; timezone: string };

export function useDashboardSale(props: Readonly<DashboardSaleOptions>) {
  const { t, locale } = useI18n();
  const store = useAdminStore();
  const detail = ref<DashboardDetail>();
  const error = ref(""); const loading = ref(false);
  let controller: AbortController | undefined;
  const original = (value: number) => formatPosAmount(value, detail.value!.sale.currency);
  const time = (value: string) => new Intl.DateTimeFormat(locale.value, { timeZone: props.timezone, dateStyle: "medium", timeStyle: "short" }).format(new Date(value));
  const totals = computed(() => detail.value ? [
    { label: t('salesDashboard.subtotal'), value: detail.value.sale.subtotal_minor },
    { label: t('salesDashboard.discounts'), value: -detail.value.sale.discount_minor },
    { label: t('salesDashboard.tax'), value: detail.value.sale.tax_minor },
    { label: t('salesDashboard.rounding'), value: detail.value.sale.total_minor - (detail.value.sale.subtotal_minor - detail.value.sale.discount_minor + detail.value.sale.tax_minor) },
  ] : []);
  async function load() {
    controller?.abort(); const request = new AbortController(); controller = request;
    loading.value = true; error.value = ''; detail.value = undefined;
    try { const result = await store.request(`/api/admin/pos/dashboard/sales/${encodeURIComponent(props.id)}?${props.query}`, { signal: request.signal }); if (!request.signal.aborted) detail.value = result; }
    catch (cause) { if (!request.signal.aborted) error.value = cause instanceof Error ? cause.message : t('selling.loadFailed'); }
    finally { if (!request.signal.aborted) loading.value = false; }
  }
  watch(() => [props.id, props.query], load, { immediate: true });
  onBeforeUnmount(() => controller?.abort());

  return { t, detail, error, loading, original, time, totals, load };
}
