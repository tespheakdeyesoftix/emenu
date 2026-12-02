import { computed, nextTick, onMounted, onScopeDispose, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import InvoiceA4 from "../component/invoice_A4.vue";
import InvoiceA5 from "../component/invoice_a5.vue";
import TaxInvoice from "../component/tax_invoice.vue";
import type { InvoiceFormat, InvoiceSnapshot } from "../invoiceDocument";
import {
  invoiceDocumentHtml,
  invoicePaperSize,
  invoicePdf,
  printInvoiceDocument,
} from "../printInvoiceDocument";
import { fullSaleReference } from "../../../utils/saleReference";
import { downloadBlob } from "../../../utils/downloadBlob";
export function useInvoicePreview(
  props: Readonly<{ snapshot: InvoiceSnapshot }>,
) {
  const i18n = useI18n();
  const t = (key: string) => i18n.t(key, {}, { locale: props.snapshot.locale });
  const format = ref<InvoiceFormat>(props.snapshot.format);
  const snapshot = computed(() => ({
    ...props.snapshot,
    format: format.value,
  }));
  const invoiceComponent = computed(
    () => ({ a4: InvoiceA4, a5: InvoiceA5, tax: TaxInvoice })[format.value],
  );
  const formats = computed(() => [
    { label: t("saleDetail.invoiceA4"), value: "a4" },
    { label: t("saleDetail.invoiceA5"), value: "a5" },
    { label: t("saleDetail.taxInvoice"), value: "tax" },
  ]);
  const root = ref<HTMLElement | null>(null),
    viewport = ref<HTMLElement | null>(null),
    frame = ref<HTMLIFrameElement | null>(null);
  const html = ref(""),
    error = ref(""),
    busy = ref<"" | "print" | "pdf" | "xlsx">(""),
    shareOpen = ref(false),
    fitWidth = ref(true);
  const availableWidth = ref(800),
    frameHeight = ref(1123);
  let observer: ResizeObserver | undefined;
  let controller: AbortController | undefined;
  const paper = computed(() => (format.value === "a5" ? "A5" : "A4"));
  const pageWidth = computed(
    () => (invoicePaperSize(paper.value).width * 96) / 25.4,
  );
  const scale = computed(() =>
    fitWidth.value ? Math.min(1, availableWidth.value / pageWidth.value) : 1,
  );
  const frameStyle = computed(() => ({
    width: pageWidth.value + "px",
    height: frameHeight.value + "px",
    transform: "scale(" + scale.value + ")",
    transformOrigin: "top left",
  }));
  const paperStyle = computed(() => ({
    width: pageWidth.value * scale.value + "px",
    height: frameHeight.value * scale.value + "px",
  }));
  async function render() {
    await nextTick();
    if (root.value) {
      html.value = invoiceDocumentHtml(
        root.value.innerHTML,
        fullSaleReference(snapshot.value.detail.sale),
        paper.value,
        snapshot.value.locale,
      );
      frameHeight.value = (invoicePaperSize(paper.value).height * 96) / 25.4;
    }
  }
  function measureFrame() {
    const doc = frame.value?.contentDocument;
    if (doc)
      frameHeight.value = Math.max(
        (invoicePaperSize(paper.value).height * 96) / 25.4,
        doc.body.scrollHeight,
        doc.documentElement.scrollHeight,
      );
  }
  function frameLoaded() {
    measureFrame();
    void frame.value?.contentDocument?.fonts.ready.then(measureFrame);
  }
  async function action(kind: "print" | "pdf" | "xlsx") {
    if (busy.value || !root.value) return;
    error.value = "";
    busy.value = kind;
    const request = new AbortController();
    controller = request;
    const filename = (
      fullSaleReference(snapshot.value.detail.sale) || "invoice"
    ).replace(/[^\p{L}\p{N}._-]/gu, "_");
    try {
      const content = root.value.innerHTML,
        title = fullSaleReference(snapshot.value.detail.sale);
      if (kind === "print")
        await printInvoiceDocument(
          content,
          title,
          paper.value,
          request.signal,
          snapshot.value.locale,
        );
      else if (kind === "pdf") {
        const blob = await invoicePdf(
          content,
          title,
          paper.value,
          request.signal,
          snapshot.value.locale,
        );
        request.signal.throwIfAborted();
        downloadBlob(blob, filename + ".pdf");
      } else {
        const { invoiceWorkbook } = await import("../invoiceWorkbook");
        const { invoiceWorkbookAssets } =
          await import("../invoiceWorkbookAssets");
        const assets = await invoiceWorkbookAssets(root.value, request.signal);
        const blob = await invoiceWorkbook(snapshot.value, t, assets);
        request.signal.throwIfAborted();
        downloadBlob(blob, filename + ".xlsx");
      }
    } catch (cause) {
      if (import.meta.env.DEV) console.error("Invoice export failed", cause);
      if (!request.signal.aborted)
        error.value = t("invoicePreview.exportFailed");
    } finally {
      if (controller === request) {
        busy.value = "";
        controller = undefined;
      }
    }
  }
  watch(
    () => props.snapshot,
    () => {
      format.value = props.snapshot.format;
    },
    { deep: false },
  );
  watch([format, () => props.snapshot], () => {
    void render();
  });
  onMounted(() => {
    void render();
    observer = new ResizeObserver((entries) => {
      availableWidth.value = Math.max(1, entries[0]?.contentRect.width || 800);
    });
    if (viewport.value) observer.observe(viewport.value);
  });
  onScopeDispose(() => {
    observer?.disconnect();
    controller?.abort();
  });
  return {
    t,
    format,
    snapshot,
    formats,
    invoiceComponent,
    root,
    viewport,
    frame,
    html,
    error,
    busy,
    shareOpen,
    fitWidth,
    frameStyle,
    paperStyle,
    frameLoaded,
    action,
  };
}
