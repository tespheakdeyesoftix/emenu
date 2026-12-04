import { computed, onBeforeUnmount, ref, watch, type Ref } from "vue";
import type { HostBooking } from "../../../../../../shared/bookingHost";
import {
  formatQuoteMoney,
  quoteAmounts,
} from "../../../../../../shared/bookingQuote";
import { useAdminStore } from "../../../stores/admin";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../../utils/salesTable";
import { useBookingText } from "../../bookings/bookingLabels";
import { useBookingColors } from "../../bookings/useBookingColors";
import type { SaleDetail } from "../saleDetail";
import type { SaleDetailProps } from "./useSaleDetail";

export function useSaleBooking(
  detail: Ref<SaleDetail | null>,
  props: Readonly<SaleDetailProps>,
) {
  const store = useAdminStore(),
    { t, status, errorMessage } = useBookingText();
  const { bookingStatusThemes } = useBookingColors();
  const summary = computed(() => detail.value?.booking ?? null);
  const canView = computed(() => store.canAccessPage("bookings"));
  const open = ref(false),
    loading = ref(false),
    error = ref("");
  const booking = ref<HostBooking | null>(null);
  let request: AbortController | undefined;
  const timezone = computed(
    () => detail.value?.sale.timezone || store.business.timezone,
  );
  const dateTime = (date: string, time: string) =>
    formatBusinessDate(date) + " · " + time.slice(0, 5);
  const summaryDate = computed(() =>
    summary.value
      ? dateTime(summary.value.arrivalDate, summary.value.arrivalTime)
      : "",
  );
  const summaryStatus = computed(() =>
    summary.value ? status(summary.value.status) : "",
  );
  const summaryTheme = computed(() =>
    summary.value
      ? bookingStatusThemes.value[summary.value.status]
      : ("gray" as const),
  );
  const statusLabel = computed(() =>
    booking.value ? status(booking.value.status) : "",
  );
  const statusTheme = computed(() =>
    booking.value
      ? bookingStatusThemes.value[booking.value.status]
      : ("gray" as const),
  );
  const local = (value: string | null) =>
    value ? formatSaleTimestamp(value, timezone.value) : "";
  const fields = computed(() => {
    const row = booking.value;
    if (!row) return [];
    return [
      { label: t("Guest name", "ឈ្មោះភ្ញៀវ"), value: row.guestName || "—" },
      { label: t("Phone number", "លេខទូរសព្ទ"), value: row.guestPhone },
      {
        label: t("Arrival", "ពេលមកដល់"),
        value: dateTime(row.arrivalDate, row.arrivalTime),
      },
      { label: t("Guests", "ភ្ញៀវ"), value: String(row.pax) },
      { label: t("Adults", "មនុស្សពេញវ័យ"), value: String(row.adults) },
      { label: t("Children", "កុមារ"), value: String(row.children) },
      { label: t("Branch", "សាខា"), value: row.branchName },
    ].filter((field) => field.value);
  });
  const notes = computed(() =>
    booking.value
      ? [
          {
            label: t("Guest preference", "ចំណូលចិត្តភ្ញៀវ"),
            value: booking.value.preferenceText || booking.value.preference,
          },
          { label: t("Guest requests", "សំណើភ្ញៀវ"), value: booking.value.note },
          {
            label: t("Internal note", "កំណត់សម្គាល់ផ្ទៃក្នុង"),
            value: booking.value.internalNote,
          },
        ].filter((row) => row.value)
      : [],
  );
  const recordFields = computed(() =>
    booking.value
      ? [
          {
            label: t("Created", "បានបង្កើត"),
            value: local(booking.value.createdAt),
          },
          {
            label: t("Checked in", "បានចូលអង្គុយ"),
            value: local(booking.value.checkedInAt),
          },
          {
            label: t("Estimated checkout", "ម៉ោងចេញប៉ាន់ស្មាន"),
            value: local(booking.value.estimateAt),
          },
          {
            label: t("Checked out", "បានចាកចេញ"),
            value: local(booking.value.checkedOutAt),
          },
          {
            label: t("Table release", "ពេលទំនេរតុ"),
            value: local(booking.value.releaseAt),
          },
        ].filter((row) => row.value)
      : [],
  );
  const quote = computed(() =>
    (booking.value?.quote ?? []).map((line) => ({
      name: [line.productName, line.portionName].filter(Boolean).join(" · "),
      detail: `${line.quantity} ${line.unit || ""} × ${formatQuoteMoney(line.unitPrice, line.currency)}`,
      total: formatQuoteMoney(quoteAmounts(line)?.total ?? 0, line.currency),
      modifiers: (line.modifiers ?? [])
        .map((modifier) => modifier.name)
        .join(", "),
      note: line.note,
    })),
  );
  function close() {
    request?.abort();
    open.value = false;
    loading.value = false;
    booking.value = null;
    error.value = "";
  }
  async function load() {
    request?.abort();
    booking.value = null;
    error.value = "";
    if (!open.value || !canView.value || !summary.value) return;
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    try {
      const result = (await store.request(
        "/api/admin/bookings/workspace/" + encodeURIComponent(summary.value.id),
        { signal: controller.signal },
      )) as { booking: HostBooking };
      if (controller.signal.aborted) return;
      if (result.booking.saleId !== props.saleId)
        throw Error(
          t(
            "This booking is no longer linked to this sale. Refresh the sale details.",
            "ការកក់នេះលែងភ្ជាប់នឹងវិក្កយបត្រនេះហើយ។ សូមផ្ទុកព័ត៌មានវិក្កយបត្រឡើងវិញ។",
          ),
        );
      booking.value = result.booking;
    } catch (cause) {
      if (!controller.signal.aborted) error.value = errorMessage(cause);
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  function show() {
    if (summary.value && canView.value) {
      open.value = true;
      void load();
    }
  }
  watch([() => props.saleId, () => props.open, () => summary.value?.id], close);
  watch(canView, (value) => {
    if (!value) close();
  });
  onBeforeUnmount(() => request?.abort());
  return {
    t,
    summary,
    summaryDate,
    summaryStatus,
    summaryTheme,
    canView,
    open,
    loading,
    error,
    booking,
    statusLabel,
    statusTheme,
    fields,
    notes,
    recordFields,
    quote,
    show,
    close,
    load,
  };
}
export type SaleBookingState = ReturnType<typeof useSaleBooking>;
