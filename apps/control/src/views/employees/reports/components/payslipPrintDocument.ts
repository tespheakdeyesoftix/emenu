import sheetStyles from "./payslipPrint.css?inline";

export function payslipPrintDocument(markup: string, locale: string) {
  const language = locale === "km" ? "km" : "en";
  return `<!doctype html><html lang="${language}"><head><meta charset="utf-8"><style>
    /*FONT_FACES*/
    @page{size:A4 portrait;margin:0}
    ${sheetStyles}
  </style></head><body>${markup}</body></html>`;
}

export function paginatePayslipDocument(doc: Document) {
  const source = doc.querySelector<HTMLElement>("[data-payslip-document]");
  if (!source) return;
  const cards = Array.from(source.children).filter((card) =>
    card.matches(".employee-slip-card"),
  );
  if (!cards.length) return;
  const perPage = Math.max(1, Number(source.dataset.perPage) || 1);
  const columns = source.dataset.layout === "cards" && perPage > 1 ? 2 : 1;
  source.style.setProperty("--slip-columns", String(columns));
  source.replaceChildren();

  function sheet() {
    const container = doc.createElement("section");
    container.className = "employee-slip-sheet";
    const body = doc.createElement("div");
    container.append(body);
    source!.append(container);
    const style = doc.defaultView!.getComputedStyle(container);
    const capacity =
      container.getBoundingClientRect().height -
      parseFloat(style.paddingTop) -
      parseFloat(style.paddingBottom);
    return { body, capacity, count: 0, oversized: false };
  }

  function cardRow(body: HTMLElement) {
    const last = body.lastElementChild;
    if (last && last.childElementCount < columns) return last;
    const row = doc.createElement("div");
    row.className = "employee-slip-row";
    body.append(row);
    return row;
  }

  let current = sheet();
  for (const card of cards) {
    if (current.count === perPage || current.oversized) current = sheet();
    let row = cardRow(current.body);
    row.append(card);
    const overflows = () =>
      current.body.getBoundingClientRect().height > current.capacity - 1;
    if (current.count && overflows()) {
      card.remove();
      if (!row.childElementCount) row.remove();
      current = sheet();
      row = cardRow(current.body);
      row.append(card);
    }
    if (!current.count && overflows()) {
      row.classList.add("employee-slip-row--oversize");
      current.oversized = true;
    }
    current.count++;
  }
}
