import { paginateInvoice } from "./invoicePagination";
import printStyles from "./component/invoice-print.css?inline";
export type InvoicePaper = "A4" | "A5";
export const invoicePaperSize = (paper: InvoicePaper) => ({
  width: paper === "A5" ? 148 : 210,
  height: paper === "A5" ? 210 : 297,
  margin: paper === "A5" ? 8 : 12,
});
const escapeHtml = (value: string) =>
  value
    .replaceAll("&", "&amp;")
    .replaceAll('"', "&quot;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;");
export function invoiceDocumentHtml(
  html: string,
  title: string,
  paper: InvoicePaper,
  locale = "en",
  documentStyles = "",
) {
  // Bring font faces into the standalone document, never application theme CSS.
  // Application theme rules must not change invoice colors or dimensions.
  // Relative font URLs must retain their stylesheet base.
  const fontFaces = new Set<string>();
  function readFonts(rules: CSSRuleList, base: string) {
    for (const rule of Array.from(rules)) {
      if (rule.type === CSSRule.FONT_FACE_RULE)
        fontFaces.add(
          rule.cssText.replace(
            /url\((['"]?)(.*?)\1\)/g,
            (_match, _quote, url: string) =>
              'url("' + new URL(url, base).href.replaceAll('"', "%22") + '")',
          ),
        );
      else if ("cssRules" in rule)
        readFonts((rule as CSSGroupingRule).cssRules, base);
    }
  }
  for (const sheet of Array.from(document.styleSheets)) {
    try {
      readFonts(sheet.cssRules, sheet.href || document.baseURI);
    } catch {
      /* Cross-origin font stylesheets are not readable through CSSOM. */
    }
  }
  const fonts = "<style>" + [...fontFaces].join("\n") + "</style>";
  const margin = invoicePaperSize(paper).margin;
  return (
    '<!doctype html><html lang="' +
    escapeHtml(locale) +
    '"><head><meta charset="utf-8"><meta name="referrer" content="no-referrer"><meta name="robots" content="noindex,nofollow"><title>' +
    escapeHtml(title) +
    '</title><base href="' +
    escapeHtml(document.baseURI) +
    '">' +
    fonts +
    "<style>@page{size:" +
    paper +
    " portrait;margin:" +
    margin +
    "mm}" +
    printStyles +
    documentStyles +
    "@media screen{body{padding:" +
    margin +
    "mm}}</style></head><body>" +
    html +
    "</body></html>"
  );
}
async function waitForAssets(doc: Document, signal: AbortSignal) {
  const loads = Array.from(doc.images)
    .filter((image) => !image.complete)
    .map(
      (image) =>
        new Promise((resolve) => {
          image.addEventListener("load", resolve, { once: true });
          image.addEventListener("error", resolve, { once: true });
        }),
    );
  await new Promise<void>((resolve, reject) => {
    const finish = (error?: unknown) => {
      clearTimeout(timer);
      signal.removeEventListener("abort", abort);
      error ? reject(error) : resolve();
    };
    const abort = () =>
      finish(signal.reason || new DOMException("Aborted", "AbortError"));
    const timer = setTimeout(() => finish(), 8000);
    signal.addEventListener("abort", abort, { once: true });
    if (signal.aborted) {
      abort();
      return;
    }
    Promise.allSettled(loads)
      .then(() => doc.fonts.ready)
      .then(
        () => finish(),
        () => finish(),
      );
  });
}
export async function prepareInvoiceDocument(
  html: string,
  title: string,
  paper: InvoicePaper,
  signal: AbortSignal,
  locale = "en",
  documentStyles = "",
) {
  signal.throwIfAborted();
  const frame = document.createElement("iframe");
  frame.title = title;
  frame.setAttribute("aria-hidden", "true");
  frame.tabIndex = -1;
  Object.assign(frame.style, {
    position: "fixed",
    width: (invoicePaperSize(paper).width * 96) / 25.4 + "px",
    height: "1px",
    left: "-100000px",
    top: "0",
    border: "0",
    pointerEvents: "none",
  });
  const dispose = () => frame.remove();
  signal.addEventListener("abort", dispose, { once: true });
  document.body.appendChild(frame);
  try {
    const doc = frame.contentDocument,
      target = frame.contentWindow;
    if (!doc || !target) throw Error("PRINT_DOCUMENT_UNAVAILABLE");
    const loaded = new Promise<void>((resolve) =>
      frame.addEventListener("load", () => resolve(), { once: true }),
    );
    doc.open();
    doc.write(invoiceDocumentHtml(html, title, paper, locale, documentStyles));
    doc.close();
    // Stylesheets and images must settle before measuring or rendering Khmer text.
    await Promise.race([
      loaded,
      new Promise((resolve) => setTimeout(resolve, 8000)),
    ]);
    await waitForAssets(doc, signal);
    await Promise.all([
      doc.fonts.load("400 10pt InterVar"),
      doc.fonts.load("700 18pt InterVar"),
      doc.fonts.load('400 10pt "eMenu Khmer"', "វិក្កយបត្រ"),
    ]);
    await doc.fonts.ready;
    signal.throwIfAborted();
    signal.removeEventListener("abort", dispose);
    return { frame, doc, target, dispose };
  } catch (error) {
    dispose();
    signal.removeEventListener("abort", dispose);
    throw error;
  }
}
export async function printInvoiceDocument(
  html: string,
  title: string,
  paper: InvoicePaper,
  signal: AbortSignal,
  locale = "en",
  documentStyles = "",
) {
  const { target, dispose } = await prepareInvoiceDocument(
    html,
    title,
    paper,
    signal,
    locale,
    documentStyles,
  );
  const timer = setTimeout(dispose, 60000);
  target.addEventListener(
    "afterprint",
    () => {
      clearTimeout(timer);
      dispose();
    },
    { once: true },
  );
  try {
    signal.throwIfAborted();
    target.print();
  } catch (error) {
    clearTimeout(timer);
    dispose();
    throw error;
  }
}
// Render paper pages separately to avoid canvas size limits on long invoices.
export async function invoicePdf(
  html: string,
  title: string,
  paper: InvoicePaper,
  signal: AbortSignal,
  locale = "en",
): Promise<Blob> {
  const { doc, dispose } = await prepareInvoiceDocument(
    html,
    title,
    paper,
    signal,
    locale,
  );
  try {
    const [{ jsPDF }, { toCanvas, getFontEmbedCSS }] = await Promise.all([
      import("jspdf"),
      import("html-to-image"),
    ]);
    signal.throwIfAborted();
    const { width, height, margin } = invoicePaperSize(paper),
      pixels = 96 / 25.4;
    const pages = paginateInvoice(
      doc,
      doc.body.firstElementChild as HTMLElement,
      width * pixels,
      height * pixels,
      margin * pixels,
    );
    await doc.fonts.ready;
    const pdf = new jsPDF({
      orientation: "portrait",
      unit: "mm",
      format: paper.toLowerCase(),
      compress: true,
    });
    pdf.setProperties({ title });
    let pageIndex = 0;
    const fontEmbedCSS = await getFontEmbedCSS(pages[0], {
      preferredFontFormat: "woff2",
      fetchRequestInit: { credentials: "omit", signal },
    });
    for (const page of pages) {
      signal.throwIfAborted();
      // Keep each page at the document origin and preserve native browser text
      // shaping through SVG, including Khmer and table column layout.
      doc.body.replaceChildren(page);
      const canvas = await toCanvas(page, {
        pixelRatio: 2,
        backgroundColor: "#ffffff",
        fontEmbedCSS,
        width: width * pixels,
        height: Math.max(height * pixels, page.scrollHeight),
        fetchRequestInit: { credentials: "omit", signal },
      });
      const pagePixels = (canvas.width * height) / width;
      if (canvas.height <= pagePixels + 4) {
        if (pageIndex++) pdf.addPage();
        pdf.addImage(
          canvas.toDataURL("image/jpeg", 0.98),
          "JPEG",
          0,
          0,
          width,
          height,
          "invoice-page-" + pageIndex,
          "FAST",
        );
        canvas.width = 0;
        canvas.height = 0;
        continue;
      }
      // An unusually tall single row/note can exceed one paper page. Preserve all
      // of it on continuation pages instead of truncating content.
      for (let offset = 0; offset < canvas.height; offset += pagePixels) {
        signal.throwIfAborted();
        if (pageIndex++) pdf.addPage();
        const slice = doc.createElement("canvas");
        slice.width = canvas.width;
        slice.height = Math.min(
          Math.ceil(pagePixels),
          canvas.height - Math.floor(offset),
        );
        const context = slice.getContext("2d");
        if (!context) throw Error("PDF_CANVAS_UNAVAILABLE");
        context.fillStyle = "#fff";
        context.fillRect(0, 0, slice.width, slice.height);
        context.drawImage(
          canvas,
          0,
          Math.floor(offset),
          slice.width,
          slice.height,
          0,
          0,
          slice.width,
          slice.height,
        );
        pdf.addImage(
          slice.toDataURL("image/jpeg", 0.98),
          "JPEG",
          0,
          0,
          width,
          (slice.height * width) / slice.width,
          "invoice-page-" + pageIndex,
          "FAST",
        );
        slice.width = 0;
        slice.height = 0;
      }
      canvas.width = 0;
      canvas.height = 0;
    }
    signal.throwIfAborted();
    return pdf.output("blob");
  } finally {
    dispose();
  }
}
