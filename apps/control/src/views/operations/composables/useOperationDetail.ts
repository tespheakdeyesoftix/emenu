import { computed, onBeforeUnmount, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import type {
  OperationCount,
  OperationDetail,
  OperationKind,
} from "../../../../../../shared/posOperations";
import { exchangeRateLabel } from "../../../../exchangeRate";
import { useAdminStore } from "../../../stores/admin";
import { formatPosAmount } from "../../../utils/currency";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../../utils/salesTable";
import {
  fullSaleReference,
  saleReferenceLabel,
} from "../../../utils/saleReference";

export function useOperationDetail(
  props: Readonly<{ kind: OperationKind; recordId: string; open?: boolean }>,
) {
  const { t } = useI18n();
  const store = useAdminStore();
  const detail = ref<OperationDetail | null>(null);
  const loading = ref(false);
  const error = ref("");
  let request: AbortController | undefined;
  const isDay = computed(() => props.kind === "working-days");
  const record = computed(() => detail.value?.record ?? null);
  const title = computed(() =>
    t(isDay.value ? "operations.dayDetail" : "operations.shiftDetail"),
  );
  const canViewDays = computed(() => store.canAccessPage("workingDays"));
  const canViewShifts = computed(() => store.canAccessPage("cashierShifts"));
  function time(value: string | null | undefined) {
    return (
      formatSaleTimestamp(
        value,
        record.value?.timezone || store.business.timezone,
      ) || "—"
    );
  }
  const infoRows = computed(() => {
    const row = record.value;
    if (!row) return [];
    return [
      {
        label: t("selling.businessDate"),
        value: formatBusinessDate(row.business_date),
      },
      { label: t("sales.columns.branch"), value: row.branch_name },
      { label: t("selling.profile"), value: row.profile_name },
      { label: t("operations.openedAt"), value: time(row.opened_at) },
      { label: t("operations.openedBy"), value: row.opened_by_name || "—" },
      {
        label: t("operations.closedAt"),
        value: row.closed_at ? time(row.closed_at) : "—",
      },
      {
        label: t("sales.columns.closedBy"),
        value: row.closed_at ? row.closed_by_name || "—" : undefined,
      },
      { label: t("operations.timezone"), value: row.timezone },
      { label: t("sales.columns.currency"), value: row.base_currency },
      {
        label: t("saleDetail.exchangeRate"),
        value: row.exchange_rate
          ? exchangeRateLabel(row.exchange_rate, row.base_currency)
          : undefined,
      },
    ].filter(
      (item) =>
        item.value !== undefined && item.value !== null && item.value !== "",
    );
  });
  const countRows = computed<OperationCount[]>(() => {
    if (!detail.value) return [];
    const summary = detail.value.summary;
    if (isDay.value || record.value?.closed_at) return summary.closing_counts;
    return summary.drawer_counts;
  });
  const hasVariance = computed(() =>
    countRows.value.some((row) => (row.variance_minor ?? 0) !== 0),
  );
  function shiftReference(row: OperationCount) {
    const shift = detail.value?.summary.shifts.find(
      (shift) => shift.id === row.shift_id,
    );
    return shift ? saleReferenceLabel(shift) : "";
  }
  const salesCards = computed(
    () =>
      detail.value?.summary.sales.map((row) => ({
        key: row.currency + ":" + row.exchange_rate,
        currency: row.currency,
        amount: formatPosAmount(row.amount_minor, row.currency),
        rows: [
          { label: t("operations.paidBills"), value: String(row.paid_bills) },
          {
            label: t("sales.columns.subtotal"),
            value: formatPosAmount(row.subtotal_minor, row.currency),
          },
          {
            label: t("sales.columns.discount"),
            value: formatPosAmount(row.discount_minor, row.currency),
          },
          {
            label: t("sales.columns.tax"),
            value: formatPosAmount(row.tax_minor, row.currency),
          },
          {
            label: t("operations.refunds"),
            value: formatPosAmount(row.refunds_minor, row.currency),
          },
          {
            label: t("sales.columns.tip"),
            value: formatPosAmount(row.tip_minor, row.currency),
          },
          { label: t("sales.columns.currencyRounding"), value: formatPosAmount(row.currency_rounding_minor ?? 0, row.currency) },
        ],
      })) ?? [],
  );
  async function load() {
    request?.abort();
    detail.value = null;
    error.value = "";
    if (!props.recordId || props.open === false) {
      loading.value = false;
      return;
    }
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    try {
      const result: OperationDetail = await store.request(
        "/api/admin/pos/" +
          props.kind +
          "/" +
          encodeURIComponent(props.recordId),
        { signal: controller.signal },
      );
      if (!controller.signal.aborted) detail.value = result;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("selling.loadFailed");
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  watch(() => [props.kind, props.recordId, props.open], load, {
    immediate: true,
  });
  onBeforeUnmount(() => request?.abort());
  return {
    t,
    detail,
    record,
    title,
    isDay,
    loading,
    error,
    canViewDays,
    canViewShifts,
    infoRows,
    countRows,
    hasVariance,
    salesCards,
    time,
    money: formatPosAmount,
    reference: saleReferenceLabel,
    fullReference: fullSaleReference,
    shiftReference,
    load,
  };
}
