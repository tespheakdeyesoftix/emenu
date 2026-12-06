import { computed, nextTick, onBeforeUnmount, reactive, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../../stores/admin";
import {
  printFontFaces,
  printSaleSummaryDocument,
} from "../../reports/sale_reports/services/printSaleSummaryDocument";
import { paginateSaleSummaryDocument } from "../../reports/sale_reports/services/paginateSaleSummaryDocument";
import {
  overviewPrintHtml,
  type OverviewPrintContext,
  type OverviewPrintDocument,
  type OverviewPrintSelection,
} from "../utils/overviewPrintDocument";

export function useOverviewPrint(config: {
  triggerId: string;
  fallbackTriggerId?: string;
  available: () => boolean;
  contextKey: () => string;
  timezone: () => string;
  sections: () => { key: string; label: string }[];
  defaults: () => OverviewPrintSelection;
  build: (
    selected: OverviewPrintSelection,
    signal: AbortSignal,
    context: OverviewPrintContext,
  ) => Promise<OverviewPrintDocument> | OverviewPrintDocument;
}) {
  const { t, locale } = useI18n(),
    store = useAdminStore();
  const optionsOpen = ref(false),
    previewOpen = ref(false),
    preparing = ref(false),
    printing = ref(false),
    ready = ref(false),
    error = ref(""),
    html = ref(""),
    title = ref("");
  const selected = reactive<OverviewPrintSelection>({}),
    sections = computed(config.sections);
  const canPreview = computed(() =>
    sections.value.some(
      (section) =>
        !["header", "filters", "footer", "comparison"].includes(section.key) &&
        selected[section.key],
    ),
  );
  let initialized = false,
    request: AbortController | undefined,
    printRequest: AbortController | undefined;
  const previewHtml = computed(() =>
    html.value.replace("/*FONT_FACES*/", () => printFontFaces()),
  );
  function openOptions() {
    if (!config.available()) return;
    if (!initialized) {
      Object.assign(selected, config.defaults());
      initialized = true;
    }
    for (const s of sections.value)
      if (typeof selected[s.key] !== "boolean") selected[s.key] = true;
    error.value = "";
    optionsOpen.value = true;
  }
  async function restoreFocus() {
    if (optionsOpen.value || previewOpen.value) return;
    await nextTick();
    const trigger = document.getElementById(config.triggerId);
    const fallback = config.fallbackTriggerId
      ? document.getElementById(config.fallbackTriggerId)
      : null;
    (trigger?.getClientRects().length ? trigger : fallback)?.focus();
  }
  function closeOptions() {
    optionsOpen.value = false;
    void restoreFocus();
  }
  function closePreview() {
    const wasOpen = previewOpen.value;
    request?.abort();
    printRequest?.abort();
    previewOpen.value = false;
    preparing.value = false;
    printing.value = false;
    ready.value = false;
    html.value = "";
    if (wasOpen) void restoreFocus();
  }
  function backToOptions() {
    request?.abort();
    printRequest?.abort();
    previewOpen.value = false;
    preparing.value = false;
    printing.value = false;
    ready.value = false;
    html.value = "";
    error.value = "";
    optionsOpen.value = true;
  }
  function printContext(): OverviewPrintContext {
    return {
      t,
      locale: locale.value,
      footer: {
        businessCode: {
          label: t("saleSummary.print.businessCode"),
          value: store.business.slug || store.business.id || "—",
        },
        pageLabel: t("saleSummary.print.pageLabel"),
        printed: t("saleSummary.print.printedDateBy", {
          date: new Intl.DateTimeFormat("en-GB", {
            timeZone: config.timezone(),
            day: "2-digit",
            month: "2-digit",
            year: "numeric",
            hour: "2-digit",
            minute: "2-digit",
            hourCycle: "h23",
          })
            .format(new Date())
            .replace(",", ""),
          printed_by:
            store.supportSession?.actorEmail ||
            store.user.displayName ||
            store.user.email ||
            "—",
        }),
      },
    };
  }
  async function openPreview() {
    if (!config.available() || preparing.value || !canPreview.value) return;
    request?.abort();
    const controller = new AbortController();
    request = controller;
    const selection = Object.fromEntries(
      sections.value.map((s) => [s.key, Boolean(selected[s.key])]),
    );
    optionsOpen.value = false;
    previewOpen.value = true;
    preparing.value = true;
    ready.value = false;
    error.value = "";
    html.value = "";
    try {
      const content = await config.build(
        selection,
        controller.signal,
        printContext(),
      );
      controller.signal.throwIfAborted();
      html.value = overviewPrintHtml(content, selection);
      title.value = content.title;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error
            ? cause.message
            : t("saleSummary.print.failed");
    } finally {
      if (request === controller) preparing.value = false;
    }
  }
  async function previewLoaded(event: Event) {
    const frame = event.target as HTMLIFrameElement,
      doc = frame.contentDocument,
      controller = request;
    if (
      !doc ||
      !previewOpen.value ||
      !html.value ||
      !controller ||
      !doc.querySelector(".report-source")
    )
      return;
    try {
      await Promise.all([
        doc.fonts.ready,
        ...Array.from(doc.images).map((image) => image.decode()),
      ]);
      if (
        controller.signal.aborted ||
        !previewOpen.value ||
        frame.contentDocument !== doc
      )
        return;
      paginateSaleSummaryDocument(doc);
      doc.body.style.width = "297mm";
      doc.body.style.margin = "0";
      const fit = () => {
        doc.documentElement.style.zoom = String(
          Math.min(1, frame.clientWidth / ((297 * 96) / 25.4)),
        );
      };
      fit();
      const observer = new ResizeObserver(fit);
      observer.observe(frame);
      controller.signal.addEventListener("abort", () => observer.disconnect(), {
        once: true,
      });
      ready.value = true;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error
            ? cause.message
            : t("saleSummary.print.failed");
    }
  }
  async function printDocument() {
    if (!ready.value || !html.value || printing.value) return;
    printRequest?.abort();
    const controller = new AbortController();
    printRequest = controller;
    printing.value = true;
    error.value = "";
    try {
      await printSaleSummaryDocument(
        html.value,
        title.value,
        controller.signal,
      );
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error
            ? cause.message
            : t("saleSummary.print.failed");
    } finally {
      if (printRequest === controller) printing.value = false;
    }
  }
  watch(
    [() => store.business.id, () => store.user.id, locale, config.contextKey],
    (identity, previous) => {
      if (identity[0] !== previous[0] || identity[1] !== previous[1]) {
        initialized = false;
        for (const key of Object.keys(selected)) delete selected[key];
      }
      optionsOpen.value = false;
      closePreview();
    },
  );
  onBeforeUnmount(() => {
    request?.abort();
    printRequest?.abort();
  });
  return reactive({
    optionsOpen,
    previewOpen,
    preparing,
    printing,
    ready,
    error,
    previewHtml,
    title,
    selected,
    sections,
    canPreview,
    openOptions,
    closeOptions,
    openPreview,
    backToOptions,
    closePreview,
    previewLoaded,
    printDocument,
    restoreFocus,
  });
}
export type OverviewPrintFlow = ReturnType<typeof useOverviewPrint>;
