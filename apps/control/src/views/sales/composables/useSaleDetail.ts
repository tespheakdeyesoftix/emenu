import { computed, onBeforeUnmount, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { exchangeRateLabel } from "../../../../exchangeRate";
import { toast } from "frappe-ui";
import { useAdminStore } from "../../../stores/admin";
import {
  formatPosAmount,
  type SupportedCurrency,
} from "../../../utils/currency";
import {
  fullSaleReference,
  saleReferenceLabel,
} from "../../../utils/saleReference";
import {
  displaySaleStatus,
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../../utils/salesTable";
import {
  saleDetailTotals,
  assignedSaleEmployees,
  saleModifierLabel,
  salePaymentTotals,
  type SaleDetail,
  type SaleDetailLine,
  type SaleDetailModifier,
  type SaleDetailPayment,
} from "../saleDetail";

export type SaleDetailProps = { saleId: string; open?: boolean };
export function useSaleDetail(props: Readonly<SaleDetailProps>) {
  const { t, locale } = useI18n();
  const store = useAdminStore();
  const detail = ref<SaleDetail | null>(null);
  const detailView = ref("details");
  const loading = ref(false);
  const error = ref("");
  const cancellationTarget = ref<{ id: string; revision: number; reference: string } | null>(null);
  const cancellationReason = ref("");
  const cancelling = ref(false);
  const cancellationError = ref("");
  let cancellationAttempt = { body: "", key: "" };
  let request: AbortController | undefined;
  const sale = computed(() => detail.value?.sale ?? null);
  const canCancelSale = computed(() => !store.isReadOnly && Boolean(detail.value?.can_cancel));
  const canRecordPayment = computed(() => {
    const row = sale.value;
    return Boolean(
      !store.isReadOnly &&
      row?.origin === "admin" &&
      !row.reverses_sale_id &&
      (row.status === "open" || row.status === "submitted") &&
      (row.balance_minor ?? 0) > 0,
    );
  });
  const reference = computed(() =>
    sale.value ? saleReferenceLabel(sale.value) : "",
  );
  const fullReference = computed(() =>
    sale.value ? fullSaleReference(sale.value) : props.saleId,
  );
  const statusLabel = computed(() =>
    sale.value ? sale.value.payment_status === "partially_paid" ? t("saleForm.paymentStatuses.partially_paid") : t("selling.statuses." + displaySaleStatus(sale.value)) : "",
  );
  const statusTheme = computed<"gray" | "green" | "blue" | "amber" | "red">(
    () => {
      if (!sale.value) return "gray";
      if (sale.value.payment_status === "partially_paid") return "amber";
      const status = displaySaleStatus(sale.value);
      return status === "paid"
        ? "green"
        : status === "reversal" ||
            status === "reversed" ||
            status === "cancelled"
          ? "red"
          : status === "bill_requested"
            ? "amber"
            : status === "submitted"
              ? "blue"
              : "gray";
    },
  );
  const timezone = computed(
    () => sale.value?.timezone || store.business.timezone,
  );
  function money(value: number, currency?: SupportedCurrency) {
    return formatPosAmount(
      value,
      currency || sale.value?.currency || store.business.currency,
    );
  }
  function assignedEmployees(line: SaleDetailLine) {
    return assignedSaleEmployees(line, money, t);
  }
  function time(value: string | null | undefined) {
    return formatSaleTimestamp(value, timezone.value) || "—";
  }
  const totals = computed(() =>
    detail.value ? saleDetailTotals(detail.value, t) : [],
  );
  const payable = computed(() =>
    sale.value ? money(sale.value.total_minor + sale.value.tip_minor + (sale.value.currency_rounding_minor ?? 0)) : "",
  );
  const itemQuantity = computed(
    () =>
      detail.value?.lines.reduce((sum, line) => sum + line.quantity, 0) ?? 0,
  );
  const paymentTotals = computed(() =>
    salePaymentTotals(detail.value?.payments ?? []),
  );
  const noteRows = computed(() =>
    sale.value
      ? [
          { label: t("sales.columns.note"), value: sale.value.note },
          { label: t("sales.columns.reason"), value: sale.value.reason },
          {
            label: t("saleDetail.billDiscountNote"),
            value: sale.value.bill_discount_note,
          },
        ].filter((row) => row.value)
      : [],
  );
  const infoRows = computed(() => {
    const row = sale.value;
    if (!row) return [];
    return [
      { label: t("selling.customer"), value: row.customer_name },
      {
        label: t("pages.orders.table"),
        value: [row.table_group_name, row.table_label || row.table_code]
          .filter(Boolean)
          .join(" · "),
      },
      {
        label: t("sales.columns.guests"),
        value: row.guest_cover == null ? "" : String(row.guest_cover),
      },
      { label: t("saleTypes.saleType"), value: row.sale_type_name },
      {
        label: t("sales.columns.deliveryCompany"),
        value: row.delivery_company_name,
      },
      { label: t("sales.columns.branch"), value: row.branch_name },
      { label: t("selling.profile"), value: row.profile_name },
    ].filter((item) => item.value !== "" && item.value != null);
  });
  const recordRows = computed(() => {
    const row = sale.value;
    if (!row) return [];
    return [
      {
        label: t("selling.businessDate"),
        value: formatBusinessDate(row.business_date),
      },
      { label: t("sales.columns.createdAt"), value: time(row.created_at) },
      { label: t("sales.columns.createdBy"), value: row.created_by_name },
      { label: t("saleForm.createdSource"), value: row.created_source ? t("saleForm.sources." + row.created_source) : "" },
      {
        label: t("sales.columns.closedAt"),
        value: row.settled_at ? time(row.settled_at) : "",
      },
      {
        label: t("sales.columns.closedBy"),
        value: row.settled_at ? row.settled_by_name : "",
      },
      {
        label: t("sales.columns.updatedAt"),
        value:
          row.updated_at !== row.created_at && row.updated_at !== row.settled_at
            ? time(row.updated_at)
            : "",
      },
      { label: t("sales.columns.workingDay"), value: row.working_day_number },
      {
        label: t("sales.columns.cashierShift"),
        value: row.cashier_shift_number,
      },
      {
        label: t("saleDetail.exchangeRate"),
        value: detail.value?.payments.some(
          (payment) => payment.currency !== row.currency,
        )
          ? exchangeRateLabel(row.secondary_exchange_rate, row.currency)
          : "",
      },
    ].filter((item) => item.value !== "" && item.value != null);
  });
  function modifierLabel(modifier: SaleDetailModifier) {
    return saleModifierLabel(modifier, locale.value);
  }
  function modifierPrice(modifier: SaleDetailModifier) {
    return modifier.price_minor
      ? (modifier.price_minor > 0 ? "+" : "") + money(modifier.price_minor)
      : "";
  }
  function lineStatusLabel(line: SaleDetailLine) {
    return t("saleDetail.lineStatuses." + line.status);
  }
  function lineStatusTheme(
    line: SaleDetailLine,
  ): "gray" | "green" | "blue" | "red" {
    return line.status === "void" || line.status === "cancelled"
      ? "red"
      : line.status === "paid"
        ? "green"
        : line.status === "submitted"
          ? "blue"
          : "gray";
  }
  function paymentLabel(payment: SaleDetailPayment) {
    return t("saleDetail.paymentEntries." + payment.entry_type);
  }
  async function copyReference() {
    try {
      await navigator.clipboard.writeText(fullReference.value);
      toast.success(t("saleDetail.copied"));
    } catch {
      toast.error(t("saleDetail.copyFailed"));
    }
  }
  function requestCancellation() {
    const row = sale.value;
    if (!row || !canCancelSale.value) return;
    cancellationTarget.value = { id: row.id, revision: row.revision, reference: reference.value };
    cancellationReason.value = "";
    cancellationError.value = "";
    cancellationAttempt = { body: "", key: "" };
  }
  function dismissCancellation() {
    if (!cancelling.value) cancellationTarget.value = null;
  }
  async function cancelSale() {
    const target = cancellationTarget.value;
    if (!target || target.id !== sale.value?.id || !canCancelSale.value || cancelling.value) return false;
    const body = JSON.stringify({ revision: target.revision, reason: cancellationReason.value.trim() });
    if (body !== cancellationAttempt.body)
      cancellationAttempt = { body, key: crypto.randomUUID() };
    cancelling.value = true;
    cancellationError.value = "";
    try {
      await store.request("/api/admin/pos/sales/" + encodeURIComponent(target.id) + "/cancel", {
        method: "POST",
        headers: { "Idempotency-Key": cancellationAttempt.key },
        body,
      });
      cancellationTarget.value = null;
      toast.success(t("saleForm.saleCancelled"));
      void load();
      return true;
    } catch (cause) {
      cancellationError.value = cause instanceof Error ? cause.message : t("saleForm.cancelSaleFailed");
      return false;
    } finally {
      cancelling.value = false;
    }
  }
  async function load() {
    request?.abort();
    detail.value = null;
    error.value = "";
    if (!props.saleId || props.open === false) {
      loading.value = false;
      return;
    }
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    try {
      const result: SaleDetail = await store.request(
        "/api/admin/pos/sales/" + encodeURIComponent(props.saleId),
        { signal: controller.signal },
      );
      if (!controller.signal.aborted) detail.value = result;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("saleDetail.loadFailed");
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  watch(() => [props.saleId, props.open], load, { immediate: true });
  watch(() => props.saleId, dismissCancellation);
  onBeforeUnmount(() => request?.abort());
  return {
    t,
    detail,
    detailView,
    sale,
    canCancelSale,
    cancellationTarget,
    cancellationReason,
    cancellationError,
    cancelling,
    requestCancellation,
    dismissCancellation,
    cancelSale,
    canRecordPayment,
    loading,
    error,
    reference,
    fullReference,
    statusLabel,
    statusTheme,
    timezone,
    totals,
    payable,
    itemQuantity,
    paymentTotals,
    infoRows,
    noteRows,
    recordRows,
    money,
    assignedEmployees,
    time,
    modifierLabel,
    modifierPrice,
    lineStatusLabel,
    lineStatusTheme,
    paymentLabel,
    copyReference,
    load,
    saleReferenceLabel,
  };
}
