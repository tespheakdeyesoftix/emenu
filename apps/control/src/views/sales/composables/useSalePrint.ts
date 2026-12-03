import { computed, shallowRef, toRaw } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../../stores/admin";
import type { SaleDetail } from "../saleDetail";
import type { InvoiceFormat, InvoiceSnapshot } from "../invoiceDocument";
import type { Ref } from "vue";
export function useSalePrint(detail: Readonly<Ref<SaleDetail | null>>) {
  const { t, locale } = useI18n();
  const store = useAdminStore();
  const previewSnapshot = shallowRef<InvoiceSnapshot | null>(null);
  function openPreview(format: InvoiceFormat) {
    if (!detail.value) return;
    previewSnapshot.value = {
      detail: structuredClone(toRaw(detail.value)),
      business: {
        name: store.business.name,
        address: store.business.address,
        phone:
          store.business.phone ||
          store.business.contactNumbers?.[0]?.number ||
          "",
        email: store.business.email,
        logoUrl: store.business.logoUrl,
      },
      format,
      locale: locale.value === "km" ? "km" : "en",
    };
  }
  const printOptions = computed(() => [
    {
      label: t("saleDetail.invoiceA4"),
      icon: "lucide-file-text",
      onClick: () => openPreview("a4"),
    },
    {
      label: t("saleDetail.invoiceA5"),
      icon: "lucide-file-text",
      onClick: () => openPreview("a5"),
    },
    {
      label: t("saleDetail.taxInvoice"),
      icon: "lucide-file-text",
      onClick: () => openPreview("tax"),
    },
  ]);
  return {
    previewSnapshot,
    printOptions,
    closePreview: () => {
      previewSnapshot.value = null;
    },
  };
}
