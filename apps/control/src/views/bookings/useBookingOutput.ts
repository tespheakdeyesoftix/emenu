import { computed, onUnmounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../stores/admin";
import bookingPrintStyles from "./booking-print.css?inline";
import { printInvoiceDocument } from "../sales/printInvoiceDocument";
import { useBookingText } from "./bookingLabels";
import type { EditorSeed } from "./useBookings";

export function useBookingOutput(record: () => EditorSeed) {
  const store = useAdminStore(),
    { locale } = useI18n(),
    { t } = useBookingText();
  const printBody = ref<HTMLElement | null>(null),
    printing = ref(false),
    error = ref("");
  const controller = new AbortController();
  onUnmounted(() => controller.abort());
  const title = computed(() =>
    [store.business.name, t("Booking", "ការកក់"), record().id]
      .filter(Boolean)
      .join(" · "),
  );
  async function print() {
    const sheet = printBody.value?.firstElementChild;
    if (!sheet || printing.value) return;
    error.value = "";
    printing.value = true;
    try {
      await printInvoiceDocument(
        sheet.outerHTML,
        title.value,
        "A4",
        controller.signal,
        locale.value,
        bookingPrintStyles,
      );
    } catch {
      if (!controller.signal.aborted)
        error.value = t(
          "Could not open the print dialog. Try again.",
          "មិនអាចបើកប្រអប់បោះពុម្ពបានទេ។ សូមព្យាយាមម្ដងទៀត។",
        );
    } finally {
      printing.value = false;
    }
  }
  return {
    printBody,
    print,
    printing,
    error,
  };
}
