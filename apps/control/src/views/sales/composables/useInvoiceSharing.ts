import { computed, onMounted, onScopeDispose, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../../stores/admin";
import type { InvoiceSnapshot } from "../invoiceDocument";
type Share = {
  id: string;
  format: string;
  locale: string;
  created_at: number;
  expires_at: number;
};
export function useInvoiceSharing(
  props: Readonly<{ snapshot: InvoiceSnapshot }>,
) {
  const { t } = useI18n(),
    store = useAdminStore();
  const shares = ref<Share[]>([]),
    url = ref(""),
    error = ref(""),
    busy = ref(false),
    copied = ref(false),
    generatedId = ref("");
  let request: AbortController | undefined;
  const path = computed(
    () =>
      "/api/admin/pos/sales/" +
      encodeURIComponent(props.snapshot.detail.sale.id) +
      "/invoice-shares",
  );
  const expiry = (value: number) =>
    new Intl.DateTimeFormat(props.snapshot.locale, {
      dateStyle: "medium",
    }).format(new Date(value * 1000));
  const label = (share: Share) =>
    t(
      share.format === "a5"
        ? "saleDetail.invoiceA5"
        : share.format === "tax"
          ? "saleDetail.taxInvoice"
          : "saleDetail.invoiceA4",
    ) +
    " · " +
    share.locale.toUpperCase();
  async function load() {
    const controller = new AbortController();
    request?.abort();
    request = controller;
    busy.value = true;
    try {
      const result = await store.request(path.value, {
        signal: controller.signal,
      });
      if (!controller.signal.aborted) shares.value = result.shares;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error
            ? cause.message
            : t("invoicePreview.shareFailed");
    } finally {
      if (request === controller && !controller.signal.aborted)
        busy.value = false;
    }
  }
  async function generate() {
    if (busy.value) return;
    busy.value = true;
    error.value = "";
    try {
      const share = await store.request(path.value, {
        method: "POST",
        body: JSON.stringify({
          format: props.snapshot.format,
          locale: props.snapshot.locale,
        }),
      });
      if (
        share.format === props.snapshot.format &&
        share.locale === props.snapshot.locale
      )
        url.value = new URL("/invoice/" + share.token, location.origin).href;
      copied.value = false;
      generatedId.value = share.id;
      shares.value = [share, ...shares.value];
    } catch (cause) {
      error.value =
        cause instanceof Error
          ? cause.message
          : t("invoicePreview.shareFailed");
    } finally {
      busy.value = false;
    }
  }
  async function revoke(id: string) {
    if (busy.value) return;
    busy.value = true;
    error.value = "";
    try {
      await store.request(path.value + "/" + encodeURIComponent(id), {
        method: "DELETE",
      });
      if (generatedId.value === id) {
        url.value = "";
        generatedId.value = "";
      }
      shares.value = shares.value.filter((share) => share.id !== id);
    } catch (cause) {
      error.value =
        cause instanceof Error
          ? cause.message
          : t("invoicePreview.shareFailed");
    } finally {
      busy.value = false;
    }
  }
  async function copy() {
    try {
      await navigator.clipboard.writeText(url.value);
      copied.value = true;
    } catch {
      error.value = t("invoicePreview.copyFailed");
    }
  }
  watch(
    () => props.snapshot.format,
    () => {
      url.value = "";
      copied.value = false;
    },
  );
  onMounted(() => {
    void load();
  });
  onScopeDispose(() => request?.abort());
  return {
    t,
    shares,
    url,
    error,
    busy,
    copied,
    expiry,
    label,
    generate,
    revoke,
    copy,
  };
}
