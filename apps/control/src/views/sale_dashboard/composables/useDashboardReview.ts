import { onBeforeUnmount, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import type { DashboardReviewKind, DashboardReviewRow } from '../../../../../../shared/posDashboard';
import { useAdminStore } from '../../../stores/admin';

export type DashboardReviewOptions = { kind: DashboardReviewKind; query: string; timezone: string };

export function useDashboardReview(props: Readonly<DashboardReviewOptions>) {
  const { t, locale } = useI18n(); const store = useAdminStore();
  const rows = ref<DashboardReviewRow[]>([]), error = ref(''), loading = ref(false), page = ref(1), total = ref(0), more = ref(false);
  let controller: AbortController | undefined;
  const time = (value: string) => new Intl.DateTimeFormat(locale.value, { timeZone: props.timezone, dateStyle: "medium", timeStyle: "short" }).format(new Date(value));
  async function load(nextPage = 1) {
    controller?.abort(); const request = new AbortController(); controller = request; loading.value = true; error.value = '';
    const query = new URLSearchParams(props.query); query.set('kind', props.kind); query.set('page', String(nextPage)); query.set('page_size', '20');
    try { const result = await store.request('/api/admin/pos/dashboard/review?' + query, { signal: request.signal }); if (!request.signal.aborted) { rows.value = result.rows; total.value = result.total; page.value = result.page; more.value = result.has_more; } }
    catch (cause) { if (!request.signal.aborted) error.value = cause instanceof Error ? cause.message : t('selling.loadFailed'); }
    finally { if (!request.signal.aborted) loading.value = false; }
  }
  watch(() => [props.kind, props.query], () => load(1), { immediate: true });
  onBeforeUnmount(() => controller?.abort());

  return { t, rows, error, loading, page, total, more, time, load };
}
