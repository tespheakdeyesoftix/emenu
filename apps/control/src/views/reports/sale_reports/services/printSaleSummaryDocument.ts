import { createApp, h, nextTick, shallowRef } from "vue";
import { paginateSaleSummaryDocument } from "./paginateSaleSummaryDocument";
import type { AxisChartProps } from "frappe-ui/charts";
import type { SaleSummaryChartType } from "../../../../../../../shared/saleSummaryChart";

export async function captureSaleSummaryChart(
  rows: { label: string }[],
  type: SaleSummaryChartType,
  showValues: boolean,
  config: Pick<
    AxisChartProps,
    "y" | "y2" | "yAxis" | "y2Axis" | "seriesConfig"
  >,
  signal: AbortSignal,
) {
  const charts = await import("frappe-ui/charts");
  signal.throwIfAborted();
  const component = {
    line: charts.LineChart,
    bar: charts.BarChart,
    area: charts.AreaChart,
  }[type];
  const host = document.createElement("div");
  Object.assign(host.style, {
    position: "fixed",
    left: "-10000px",
    top: "0",
    width: "1000px",
    height: "260px",
    pointerEvents: "none",
  });
  host.setAttribute("aria-hidden", "true");
  document.body.appendChild(host);
  const chart = shallowRef<{
    chart?: { getDataURL: (options: object) => string };
  }>();
  const app = createApp({
    render: () =>
      h(component, {
        ref: chart,
        data: rows,
        x: "label",
        ...config,
        xAxis: { type: "category" },
        showDataLabels: showValues,
        showDataPoints: rows.length < 3,
        smooth: false,
        echartOptions: { animation: false },
      }),
  });
  try {
    await document.fonts.ready;
    signal.throwIfAborted();
    app.mount(host);
    await nextTick();
    const deadline = Date.now() + 10000;
    while (!chart.value?.chart) {
      signal.throwIfAborted();
      if (Date.now() > deadline)
        throw Error("The chart could not be prepared for printing.");
      await new Promise((resolve) => setTimeout(resolve, 50));
    }
    await new Promise(requestAnimationFrame);
    await new Promise(requestAnimationFrame);
    signal.throwIfAborted();
    return chart.value.chart.getDataURL({
      type: "png",
      pixelRatio: 2,
      backgroundColor: "#ffffff",
    });
  } finally {
    app.unmount();
    host.remove();
  }
}

export function printFontFaces() {
  const result = new Set<string>();
  function read(rules: CSSRuleList, base: string) {
    for (const rule of Array.from(rules)) {
      if (rule.type === CSSRule.FONT_FACE_RULE)
        result.add(
          rule.cssText.replace(
            /url\((['"]?)(.*?)\1\)/g,
            (_match, _quote, url: string) =>
              `url("${new URL(url, base).href.replaceAll('"', "%22")}")`,
          ),
        );
      else if ("cssRules" in rule)
        read((rule as CSSGroupingRule).cssRules, base);
    }
  }
  for (const sheet of Array.from(document.styleSheets)) {
    try {
      read(sheet.cssRules, sheet.href || document.baseURI);
    } catch {
      /* Cross-origin styles are not readable. */
    }
  }
  return [...result].join("\n");
}

export async function printReportDocument(
  html: string,
  title: string,
  signal: AbortSignal,
  options: { width?: number; paginate?: (doc: Document) => unknown } = {},
) {
  signal.throwIfAborted();
  const frame = document.createElement("iframe");
  frame.title = title;
  frame.setAttribute("aria-hidden", "true");
  frame.tabIndex = -1;
  Object.assign(frame.style, {
    position: "fixed",
    left: "-10000px",
    top: "0",
    width: (options.width ?? 1040) + "px",
    height: "1px",
    border: "0",
  });
  const dispose = () => frame.remove();
  signal.addEventListener("abort", dispose, { once: true });
  document.body.appendChild(frame);
  try {
    const doc = frame.contentDocument,
      target = frame.contentWindow;
    if (!doc || !target) throw Error("The print window could not be opened.");
    const loaded = new Promise<void>((resolve) =>
      frame.addEventListener("load", () => resolve(), { once: true }),
    );
    doc.open();
    doc.write(html.replace("/*FONT_FACES*/", () => printFontFaces()));
    doc.close();
    await Promise.race([
      loaded,
      new Promise((resolve) => setTimeout(resolve, 8000)),
    ]);
    await Promise.all([
      doc.fonts.load("400 10pt InterVar"),
      doc.fonts.load('400 10pt "eMenu Khmer"', "របាយការណ៍"),
      ...Array.from(doc.images).map((image) => image.decode()),
    ]);
    await doc.fonts.ready;
    signal.throwIfAborted();
    options.paginate?.(doc);
    const timer = setTimeout(dispose, 60000);
    target.addEventListener(
      "afterprint",
      () => {
        clearTimeout(timer);
        dispose();
      },
      { once: true },
    );
    target.print();
  } catch (error) {
    dispose();
    throw error;
  } finally {
    signal.removeEventListener("abort", dispose);
  }
}

export function printSaleSummaryDocument(
  html: string,
  title: string,
  signal: AbortSignal,
) {
  return printReportDocument(html, title, signal, {
    paginate: paginateSaleSummaryDocument,
  });
}
