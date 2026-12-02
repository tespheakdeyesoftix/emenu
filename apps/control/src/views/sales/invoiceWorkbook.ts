import type { InvoiceSnapshot } from "./invoiceDocument";
import { invoiceInformation } from "./invoiceInformation";
import {
  saleDetailTotals,
  saleModifierLabel,
  salePaymentTotals,
} from "./saleDetail";
import { fullSaleReference } from "../../utils/saleReference";
import { displaySaleStatus } from "../../utils/salesTable";
import { formatPosAmount } from "../../utils/currency";
const xml = (value: string) =>
  value
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g, "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
type Run = { text: string; bold?: boolean; muted?: boolean; size?: number };
type Cell = {
  value: string | number;
  style?: number;
  span?: number;
  runs?: Run[];
};
export type InvoiceWorkbookOptions = {
  logoPng?: Uint8Array;
  logoAspect?: number;
  measureText?: (text: string, size: number, bold: boolean) => number;
};
export async function invoiceWorkbook(
  snapshot: InvoiceSnapshot,
  t: (key: string) => string,
  options: InvoiceWorkbookOptions = {},
): Promise<Blob> {
  const { detail, business, format, locale } = snapshot,
    { sale } = detail;
  const small = format === "a5",
    fontSize = small ? 8 : 9,
    titleSize = small ? 15 : 19,
    companySize = small ? 13 : 18;
  const widths =
    format === "tax"
      ? [3, 22.85, 22.85, 6.3, 12.7, 12.7, 15]
      : small
        ? [3, 11.62, 11.62, 11.62, 5.1, 11.1, 12.1]
        : [3, 19.47, 19.47, 19.47, 6.3, 12.7, 15];
  const hasLogo = Boolean(options.logoPng);
  if (hasLogo) {
    // Reserve physical cells for the logo. Indentation inside merged cells is
    // not supported by every spreadsheet viewer and can overlap the name.
    const span = format === "tax" ? 2 : 3,
      total = widths
        .slice(1, 1 + span)
        .reduce((sum, width) => sum + width * 7 + 5, 0);
    widths[1] = 7.3;
    const remaining =
      (total - (widths[1] * 7 + 5) - (span - 1) * 5) / 7 / (span - 1);
    for (let index = 2; index <= span; index++) widths[index] = remaining;
  }
  const columnPixels = widths.map((width) => width * 7 + 5);
  const rows: { cells: Cell[]; height: number }[] = [],
    merges: string[] = [];
  const txt = (value: string, style = 0, span = 1, runs?: Run[]): Cell => ({
    value,
    style,
    span,
    runs,
  });
  const money = (minor: number, style = 3): Cell => ({
    value: sale.currency === "USD" ? minor / 100 : minor,
    style,
  });
  const measure = (text: string, size: number, bold = false) =>
    options.measureText?.(text, size, bold) ??
    Array.from(text).reduce(
      (sum, char) =>
        sum + (/[\u1780-\u17ff]/.test(char) ? size * 0.8 : size * 0.67),
      0,
    );
  function wrappedLines(
    text: string,
    width: number,
    size: number,
    bold = false,
  ) {
    let lines = 0;
    for (const paragraph of text.split("\n")) {
      let lineWidth = 0;
      lines++;
      for (const char of Array.from(paragraph)) {
        const w = measure(char, size, bold);
        if (lineWidth + w > width && lineWidth) {
          lines++;
          lineWidth = 0;
        }
        lineWidth += w;
      }
    }
    return lines;
  }
  function append(cells: Cell[], minimum = 18) {
    let column = 0,
      height = minimum;
    const row = rows.length + 1,
      ranges: { column: number; span: number }[] = [];
    for (const cell of cells) {
      const span = cell.span || 1,
        style = cell.style || 0,
        size = style === 1 ? companySize : style === 7 ? titleSize : fontSize;
      const available =
        columnPixels
          .slice(column, column + span)
          .reduce((sum, value) => sum + value, 0) - 12;
      if (typeof cell.value === "string" && cell.value)
        height = Math.max(
          height,
          wrappedLines(
            cell.value,
            Math.max(20, available),
            size,
            [1, 4, 7, 9].includes(style),
          ) *
            size *
            1.65 +
            8,
        );
      ranges.push({ column, span });
      column += span;
    }
    // Excel limits each row to 409 points. Vertically merged continuation rows
    // preserve oversized descriptions instead of truncating their text.
    const rowSpan = Math.ceil(height / 385),
      part = Math.ceil(height / rowSpan);
    for (const range of ranges)
      if (range.span > 1 || rowSpan > 1)
        merges.push(
          String.fromCharCode(65 + range.column) +
            row +
            ":" +
            String.fromCharCode(64 + range.column + range.span) +
            (row + rowSpan - 1),
        );
    rows.push({ cells, height: part });
    for (let index = 1; index < rowSpan; index++)
      rows.push({ cells: [], height: part });
    return row;
  }
  const headerLeft = (value: string, style = 0) =>
    hasLogo ? [txt("", 0, 2), txt(value, style, 2)] : [txt(value, style, 4)];
  append(
    [
      ...headerLeft(business.name, 1),
      txt(
        t(format === "tax" ? "saleDetail.taxInvoice" : "saleDetail.invoice"),
        7,
        3,
      ),
    ],
    30,
  );
  append([...headerLeft(business.address), txt(fullSaleReference(sale), 6, 3)]);
  append([
    ...headerLeft(business.phone),
    txt(t("selling.statuses." + displaySaleStatus(sale)), 6, 3),
  ]);
  if (business.email) append([...headerLeft(business.email), txt("", 0, 3)]);
  append([], 12);
  const information = invoiceInformation(detail, t);
  for (let index = 0; index < information.length; index += 2) {
    const cells: Cell[] = [];
    for (const [column, item] of [
      information[index],
      information[index + 1],
    ].entries()) {
      const span = column ? 3 : 4;
      cells.push(
        item
          ? txt(item.label + "\n" + item.value, 0, span, [
              { text: item.label + "\n", muted: true, size: 8 },
              { text: item.value },
            ])
          : txt("", 0, span),
      );
    }
    append(cells, 32);
  }
  append([], 12);
  const descriptionSpan = format === "tax" ? 2 : 3;
  const header = append(
    [
      txt("#", 2),
      txt(t("saleDetail.invoiceDescription"), 2, descriptionSpan),
      txt(t("saleDetail.invoiceQuantity"), 16),
      txt(t("saleDetail.invoiceUnitPrice"), 16),
      ...(format === "tax" ? [txt(t("sales.columns.discount"), 16)] : []),
      txt(
        t(
          format === "tax"
            ? "saleDetail.invoiceNetAmount"
            : "saleDetail.invoiceAmount",
        ),
        16,
      ),
    ],
    26,
  );
  for (const [index, line] of detail.lines.entries()) {
    const secondary = [
      [line.portion_name, line.product_code].filter(Boolean).join(" · "),
      line.modifiers
        .map((modifier) => saleModifierLabel(modifier, locale))
        .join(" · "),
      line.note,
      line.is_free ? t("saleDetail.complimentary") : null,
    ]
      .filter(Boolean)
      .join("\n");
    const description = line.product_name + (secondary ? "\n" + secondary : "");
    append(
      [
        { value: index + 1, style: 13 },
        txt(description, 13, descriptionSpan, [
          { text: line.product_name, bold: true },
          ...(secondary
            ? [
                {
                  text: "\n" + secondary,
                  muted: true,
                  size: Math.max(7, fontSize - 1),
                },
              ]
            : []),
        ]),
        { value: line.quantity, style: 14 },
        money(line.unit_price_minor, 15),
        ...(format === "tax" ? [money(line.discount_minor, 15)] : []),
        money(
          format === "tax"
            ? line.subtotal_minor - line.discount_minor
            : line.total_minor,
          15,
        ),
      ],
      28,
    );
  }
  if (!detail.lines.length) append([txt(t("saleDetail.noItems"), 0, 7)], 28);
  append([], 16);
  const notes: Cell[] = [];
  if (sale.note) {
    notes.push(txt(t("sales.columns.note"), 9, 4), txt(sale.note, 0, 4));
  }
  if (sale.tax_mode === "inclusive")
    notes.push(txt(t("saleDetail.taxIncluded"), 10, 4));
  if (detail.payments.length) {
    notes.push(txt(t("saleDetail.payments"), 9, 4));
    for (const payment of detail.payments)
      notes.push(
        txt(
          payment.payment_type_name +
            " · " +
            t("saleDetail.paymentEntries." + payment.entry_type) +
            " · " +
            formatPosAmount(payment.amount_minor, payment.currency) +
            (payment.reference ? " · " + payment.reference : ""),
          0,
          4,
        ),
      );
    for (const payment of salePaymentTotals(detail.payments))
      notes.push(
        txt(
          t("saleDetail.netReceived") +
            " (" +
            payment.currency +
            "): " +
            formatPosAmount(payment.amount, payment.currency),
          9,
          4,
        ),
      );
  }
  const totals = saleDetailTotals(detail, t);
  for (let index = 0; index < Math.max(notes.length, totals.length); index++) {
    const total = totals[index];
    append(
      [
        notes[index] || txt("", 0, 4),
        txt(
          total?.label || "",
          total?.emphasis ? 4 : total?.nested ? 10 : 0,
          2,
        ),
        total ? money(total.value, total.emphasis ? 5 : 3) : txt(""),
      ],
      total?.emphasis ? 28 : 20,
    );
  }
  if (format === "tax") {
    append([], 62);
    append(
      [
        txt(t("saleDetail.customerSignature"), 8, 4),
        txt(t("saleDetail.authorizedSignature"), 8, 3),
      ],
      24,
    );
  }
  append([], 22);
  append([txt(t("saleDetail.invoiceThanks"), 8, 7)], 24);
  append([txt(sale.profile_name + " · " + sale.timezone, 8, 7)], 20);
  const end = rows.length;
  const declaration = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main",
    office =
      "http://schemas.openxmlformats.org/officeDocument/2006/relationships",
    rels = "http://schemas.openxmlformats.org/package/2006/relationships";
  const { default: JSZip } = await import("jszip");
  const zip = new JSZip();
  const sheetRows = rows
    .map(({ cells, height }, index) => {
      let column = 0;
      return (
        '<row r="' +
        (index + 1) +
        '" ht="' +
        height +
        '" customHeight="1">' +
        cells
          .map((cell) => {
            const address = String.fromCharCode(65 + column) + (index + 1);
            column += cell.span || 1;
            const prefix =
              '<c r="' + address + '" s="' + (cell.style || 0) + '"';
            if (typeof cell.value === "number" && Number.isFinite(cell.value))
              return prefix + ' t="n"><v>' + cell.value + "</v></c>";
            const content = cell.runs
              ? cell.runs
                  .map(
                    (run) =>
                      '<r><rPr><rFont val="Noto Sans Khmer"/><sz val="' +
                      (run.size || fontSize) +
                      '"/>' +
                      (run.bold ? "<b/>" : "") +
                      '<color rgb="' +
                      (run.muted ? "FF6B7280" : "FF111827") +
                      '"/></rPr><t xml:space="preserve">' +
                      xml(run.text) +
                      "</t></r>",
                  )
                  .join("")
              : '<t xml:space="preserve">' + xml(String(cell.value)) + "</t>";
            return prefix + ' t="inlineStr"><is>' + content + "</is></c>";
          })
          .join("") +
        "</row>"
      );
    })
    .join("");
  zip.file(
    "[Content_Types].xml",
    declaration +
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>' +
      (hasLogo
        ? '<Default Extension="png" ContentType="image/png"/><Override PartName="/xl/drawings/drawing1.xml" ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/>'
        : "") +
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>',
  );
  zip.file(
    "_rels/.rels",
    declaration +
      '<Relationships xmlns="' +
      rels +
      '"><Relationship Id="rId1" Type="' +
      office +
      '/officeDocument" Target="xl/workbook.xml"/></Relationships>',
  );
  zip.file(
    "xl/workbook.xml",
    declaration +
      '<workbook xmlns="' +
      main +
      '" xmlns:r="' +
      office +
      '"><sheets><sheet name="Invoice" sheetId="1" r:id="rId1"/></sheets><definedNames><definedName name="_xlnm.Print_Area" localSheetId="0">Invoice!$A$1:$G$' +
      end +
      '</definedName><definedName name="_xlnm.Print_Titles" localSheetId="0">Invoice!$' +
      header +
      ":$" +
      header +
      "</definedName></definedNames></workbook>",
  );
  zip.file(
    "xl/_rels/workbook.xml.rels",
    declaration +
      '<Relationships xmlns="' +
      rels +
      '"><Relationship Id="rId1" Type="' +
      office +
      '/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="' +
      office +
      '/styles" Target="styles.xml"/></Relationships>',
  );
  const currency =
    sale.currency === "USD"
      ? "&quot;$&quot;#,##0.00;-&quot;$&quot;#,##0.00"
      : "#,##0 &quot;៛&quot;;-#,##0 &quot;៛&quot;";
  const xf = (
    font = 0,
    fill = 0,
    border = 0,
    num = 0,
    align = "left",
    indent = 0,
  ) =>
    '<xf numFmtId="' +
    num +
    '" fontId="' +
    font +
    '" fillId="' +
    fill +
    '" borderId="' +
    border +
    '" xfId="0" applyAlignment="1" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1"><alignment vertical="top" horizontal="' +
    align +
    '" wrapText="1"' +
    (indent ? ' indent="' + indent + '"' : "") +
    "/></xf>";
  const fonts = [
    { size: fontSize },
    { size: companySize, bold: true },
    { size: fontSize, bold: true },
    { size: titleSize, bold: true },
    { size: Math.max(7, fontSize - 1), color: "FF6B7280" },
  ]
    .map(
      (font) =>
        "<font>" +
        (font.bold ? "<b/>" : "") +
        '<sz val="' +
        font.size +
        '"/><name val="Noto Sans Khmer"/><color rgb="' +
        (font.color || "FF111827") +
        '"/></font>',
    )
    .join("");
  const styles = [
    xf(),
    xf(1),
    xf(2, 2, 1),
    xf(0, 0, 0, 164, "right"),
    xf(2, 0, 2),
    xf(2, 0, 2, 164, "right"),
    xf(0, 0, 0, 0, "right"),
    xf(3, 0, 0, 0, "right"),
    xf(4, 0, 0, 0, "center"),
    xf(2),
    xf(4),
    xf(1, 0, 0, 0, "left", 10),
    xf(0, 0, 0, 0, "left", 10),
    xf(0, 0, 1),
    xf(0, 0, 1, 0, "right"),
    xf(0, 0, 1, 164, "right"),
    xf(2, 2, 1, 0, "right"),
  ];
  zip.file(
    "xl/styles.xml",
    declaration +
      '<styleSheet xmlns="' +
      main +
      '"><numFmts count="1"><numFmt numFmtId="164" formatCode="' +
      currency +
      '"/></numFmts><fonts count="5">' +
      fonts +
      '</fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FFF3F4F6"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="3"><border/><border><bottom style="thin"><color rgb="FFE5E7EB"/></bottom></border><border><top style="medium"><color rgb="FF111827"/></top></border></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="' +
      styles.length +
      '">' +
      styles.join("") +
      '</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>',
  );
  const columns = widths
    .map(
      (width, index) =>
        '<col min="' +
        (index + 1) +
        '" max="' +
        (index + 1) +
        '" width="' +
        width +
        '" customWidth="1"/>',
    )
    .join("");
  const margin = (small ? 8 : 12) / 25.4;
  zip.file(
    "xl/worksheets/sheet1.xml",
    declaration +
      '<worksheet xmlns="' +
      main +
      '" xmlns:r="' +
      office +
      '"><sheetPr><pageSetUpPr fitToPage="1"/></sheetPr><dimension ref="A1:G' +
      end +
      '"/><sheetViews><sheetView workbookViewId="0" showGridLines="0"/></sheetViews><cols>' +
      columns +
      "</cols><sheetData>" +
      sheetRows +
      '</sheetData><mergeCells count="' +
      merges.length +
      '">' +
      merges.map((ref) => '<mergeCell ref="' + ref + '"/>').join("") +
      '</mergeCells><printOptions horizontalCentered="1"/><pageMargins left="' +
      margin +
      '" right="' +
      margin +
      '" top="' +
      margin +
      '" bottom="' +
      margin +
      '" header="0.2" footer="0.2"/><pageSetup paperSize="' +
      (small ? 11 : 9) +
      '" orientation="portrait" fitToWidth="1" fitToHeight="0"/>' +
      (hasLogo ? '<drawing r:id="rId1"/>' : "") +
      "</worksheet>",
  );
  if (hasLogo) {
    zip.file("xl/media/logo.png", options.logoPng!);
    const aspect = options.logoAspect || 1,
      w = 64 * Math.min(1, aspect),
      h = 64 / Math.max(1, aspect),
      cx = Math.round(w * 9525),
      cy = Math.round(h * 9525);
    zip.file(
      "xl/worksheets/_rels/sheet1.xml.rels",
      declaration +
        '<Relationships xmlns="' +
        rels +
        '"><Relationship Id="rId1" Type="' +
        office +
        '/drawing" Target="../drawings/drawing1.xml"/></Relationships>',
    );
    zip.file(
      "xl/drawings/_rels/drawing1.xml.rels",
      declaration +
        '<Relationships xmlns="' +
        rels +
        '"><Relationship Id="rId1" Type="' +
        office +
        '/image" Target="../media/logo.png"/></Relationships>',
    );
    zip.file(
      "xl/drawings/drawing1.xml",
      declaration +
        '<xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><xdr:oneCellAnchor><xdr:from><xdr:col>0</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>0</xdr:row><xdr:rowOff>19050</xdr:rowOff></xdr:from><xdr:ext cx="' +
        cx +
        '" cy="' +
        cy +
        '"/><xdr:pic><xdr:nvPicPr><xdr:cNvPr id="1" name="Business logo"/><xdr:cNvPicPr><a:picLocks noChangeAspect="1"/></xdr:cNvPicPr></xdr:nvPicPr><xdr:blipFill><a:blip xmlns:r="' +
        office +
        '" r:embed="rId1"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill><xdr:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="' +
        cx +
        '" cy="' +
        cy +
        '"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr></xdr:pic><xdr:clientData/></xdr:oneCellAnchor></xdr:wsDr>',
    );
  }
  const data = await zip.generateAsync({
    type: "uint8array",
    compression: "DEFLATE",
  });
  return new Blob([new Uint8Array(data)], {
    type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  });
}
