// Lay out real paper pages before rasterization so font metrics, complete rows
// and the final footer use the same browser layout as the invoice preview.
export function paginateInvoice(
  doc: Document,
  source: HTMLElement,
  width: number,
  height: number,
  margin: number,
): HTMLElement[] {
  const template = source.cloneNode(false) as HTMLElement;
  template.style.width = "100%";
  const blocks = Array.from(source.children).map(
    (node) => node.cloneNode(true) as HTMLElement,
  );
  const pages: HTMLElement[] = [],
    container = doc.createElement("div");
  doc.body.style.padding = "0";
  doc.body.replaceChildren(container);
  function createPage() {
    const page = doc.createElement("section");
    Object.assign(page.style, {
      width: width + "px",
      minHeight: height + "px",
      padding: margin + "px",
      boxSizing: "border-box",
      background: "#fff",
    });
    const content = template.cloneNode(false) as HTMLElement;
    page.append(content);
    container.append(page);
    pages.push(page);
    return { page, content };
  }
  let current = createPage();
  function overflows() {
    return (
      current.content.getBoundingClientRect().bottom -
        current.page.getBoundingClientRect().top >
      height - margin + 0.5
    );
  }
  function append(block: HTMLElement) {
    const hasContent = current.content.children.length > 0;
    current.content.append(block);
    if (hasContent && overflows()) {
      block.remove();
      current = createPage();
      current.content.append(block);
    }
  }
  for (let index = 0; index < blocks.length; index++) {
    const block = blocks[index];
    if (block.matches(".invoice-items")) {
      const original = block as HTMLTableElement,
        rows = Array.from(original.tBodies[0]?.rows || []);
      const tableTemplate = original.cloneNode(false) as HTMLTableElement;
      for (const node of Array.from(original.children))
        if (node.tagName !== "TBODY")
          tableTemplate.append(node.cloneNode(true));
      function startTable() {
        const table = tableTemplate.cloneNode(true) as HTMLTableElement,
          body = doc.createElement("tbody");
        table.append(body);
        current.content.append(table);
        return { table, body };
      }
      let currentTable = startTable();
      for (const row of rows) {
        currentTable.body.append(row);
        if (
          overflows() &&
          (currentTable.body.rows.length > 1 ||
            current.content.children.length > 1)
        ) {
          row.remove();
          if (!currentTable.body.rows.length) currentTable.table.remove();
          current = createPage();
          currentTable = startTable();
          currentTable.body.append(row);
        }
      }
      continue;
    }
    if (block.matches(".invoice-bottom")) {
      const tail = doc.createElement("div");
      tail.append(block);
      while (
        index + 1 < blocks.length &&
        blocks[index + 1].matches(".invoice-signatures,.invoice-footer")
      )
        tail.append(blocks[++index]);
      append(tail);
      continue;
    }
    append(block);
  }
  return pages;
}
