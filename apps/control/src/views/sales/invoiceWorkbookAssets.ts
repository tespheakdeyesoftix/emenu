import type { InvoiceWorkbookOptions } from "./invoiceWorkbook";
export async function invoiceWorkbookAssets(
  root: HTMLElement,
  signal: AbortSignal,
): Promise<InvoiceWorkbookOptions> {
  const canvas = document.createElement("canvas"),
    context = canvas.getContext("2d");
  const options: InvoiceWorkbookOptions = {
    measureText: (text, size, bold) => {
      if (!context) return text.length * size * 0.67;
      context.font =
        (bold ? "700 " : "400 ") + size + 'pt InterVar, "eMenu Khmer", Arial';
      return context.measureText(text).width;
    },
  };
  const logo = root.querySelector<HTMLImageElement>(".invoice-logo");
  if (!logo) return options;
  try {
    const response = await fetch(logo.src, {
      credentials: "omit",
      signal: AbortSignal.any([signal, AbortSignal.timeout(5000)]),
    });
    if (!response.ok) return options;
    const bitmap = await createImageBitmap(await response.blob());
    const target = document.createElement("canvas");
    target.width = 160;
    target.height = 160;
    const draw = target.getContext("2d");
    if (!draw) {
      bitmap.close();
      return options;
    }
    const aspect = bitmap.width / bitmap.height;
    target.width = Math.round(160 * Math.min(1, aspect));
    target.height = Math.round(160 / Math.max(1, aspect));
    draw.drawImage(bitmap, 0, 0, target.width, target.height);
    bitmap.close();
    const png = await new Promise<Blob | null>((resolve) =>
      target.toBlob(resolve, "image/png"),
    );
    if (png) {
      options.logoPng = new Uint8Array(await png.arrayBuffer());
      options.logoAspect = aspect;
    }
  } catch (cause) {
    if (signal.aborted)
      throw cause; /* Cross-origin logos without CORS cannot be embedded in an Excel file. */
  }
  return options;
}
