// Measure with the loaded print fonts before printing. Each section is one
// physical A4 landscape page, with an optional footer inside the page's padding.
export function paginateSaleSummaryDocument(doc: Document) {
  const source = doc.querySelector<HTMLElement>(".report-source");
  const footer = doc.querySelector<HTMLElement>("body > footer");
  if (!source) throw Error("The report print layout is incomplete.");
  const footerTemplate = footer;
  const blocks = Array.from(source.children) as HTMLElement[];
  const tableWidths = new Map(
    Array.from(source.querySelectorAll("table")).map((table) => [
      table,
      Array.from(table.tHead?.rows[0]?.cells || []).map(
        (cell) => cell.getBoundingClientRect().width,
      ),
    ]),
  );
  const pages: HTMLElement[] = [];
  doc.body.replaceChildren();
  doc.body.classList.add("paginated-report");
  function createPage() {
    const page = doc.createElement("section");
    page.className = "report-page";
    const content = doc.createElement("div");
    content.className = "report-page-content";
    page.append(content);
    if (footerTemplate) page.append(footerTemplate.cloneNode(true));
    doc.body.append(page);
    pages.push(page);
    return { page, content };
  }
  let current = createPage();
  function overflows() {
    const last = current.content.lastElementChild;
    return Boolean(
      last &&
      last.getBoundingClientRect().bottom >
        current.content.getBoundingClientRect().bottom + 0.5,
    );
  }
  function append(block: HTMLElement) {
    const occupied = current.content.children.length > 0;
    current.content.append(block);
    if (occupied && overflows()) {
      block.remove();
      current = createPage();
      current.content.append(block);
    }
  }
  for (const block of blocks) {
    if (block.tagName !== "TABLE") {
      append(block);
      continue;
    }
    const table = block as HTMLTableElement;
    if (table.dataset.columnBand === "next" && current.content.children.length)
      current = createPage();
    const rows = Array.from(table.tBodies[0]?.rows || []);
    const template = table.cloneNode(false) as HTMLTableElement;
    template.style.tableLayout = "fixed";
    const explicit = table.querySelector("colgroup");
    const columns = explicit
      ? (explicit.cloneNode(true) as HTMLTableColElement)
      : doc.createElement("colgroup");
    for (const width of explicit ? [] : tableWidths.get(table) || []) {
      const column = doc.createElement("col");
      column.style.width = width + "px";
      columns.append(column);
    }
    template.append(columns);
    if (table.tHead) template.append(table.tHead.cloneNode(true));
    function startTable() {
      const fragment = template.cloneNode(true) as HTMLTableElement;
      const body = doc.createElement("tbody");
      fragment.append(body);
      current.content.append(fragment);
      return { table: fragment, body };
    }
    let part = startTable();
    for (const row of rows) {
      part.body.append(row);
      if (
        overflows() &&
        (part.body.rows.length > 1 || current.content.children.length > 1)
      ) {
        row.remove();
        if (!part.body.rows.length) part.table.remove();
        current = createPage();
        part = startTable();
        part.body.append(row);
      }
    }
  }
  pages.forEach((page, index) => {
    const number = page.querySelector("[data-page-number]");
    const total = page.querySelector("[data-page-total]");
    if (number) number.textContent = String(index + 1);
    if (total) total.textContent = String(pages.length);
  });
  return pages;
}
