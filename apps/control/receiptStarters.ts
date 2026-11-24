import { receiptCopies, type Design, type DesignType } from "./receiptDesign";
export const designNames = {
  pos_receipt: "POS receipt",
  kot: "KOT",
  label_sticker: "Label sticker",
};

const descriptions = `    header: { underline: true }
    description:
      - { field: code, inline: true }
      - { field: name, inline: true }
      - { field: portion, hide_if: Normal, prefix: "· " }
      - { field: modifiers, prefix: "+ " }
      - { field: note, prefix: "✎ " }`;

export function starterYaml(type: DesignType): string {
  const sticker = type === "label_sticker";
  const header =
    type === "pos_receipt"
      ? `  - columns:
      - - { logo_mm: 15 }
      - - { text: "{{business.name_km}}", bold: true, size_pt: 15 }
        - { text: "{{business.name_en}}" }
        - { text: "{{business.contact}}" }
        - { text: "VATTIN: {{business.vattin}}", when_present: business.vattin }
    widths: [1, 3]
  - columns:
      - - { text: "Bill {{bill.number}}" }
        - { text: "Table {{bill.table}}" }
      - - { text: "{{bill.date}}", align: right }
        - { text: "{{bill.cashier}}", align: right }`
      : type === "kot"
        ? `  - { text: "KOT · {{printer.name}}", bold: true, size_pt: 16 }
  - { text: "Table {{bill.table}} · {{bill.number}}" }`
        : `  - { text: "{{bill.number}} · {{bill.table}}", bold: true }`;
  return `version: 1
paper_mm: ${sticker ? 58 : 80}
${sticker ? "height_mm: 45\nrepeat: order_quantity\n" : ""}font: Noto Sans Khmer
# Override business data here when needed, for example
# business: { name_km: "ឈ្មោះអាជីវកម្ម", name_en: "Business name", vattin: "VAT number" }
size_pt: ${sticker ? 9 : 10}
blocks:
${header}
  - divider: true
  - items:
      - { field: description, label: "បរិយាយ", width: 55 }
${sticker ? "" : '      - { field: quantity, label: "Qty", width: 10 }\n'}${type === "pos_receipt" ? '      - { field: price, label: "Price", width: 15 }\n      - { field: amount, label: "Amount", width: 20 }\n' : ""}${descriptions}
${
  type === "pos_receipt"
    ? `  - divider: true
  - { text: "Subtotal   {{sale.subtotal}}", align: right }
  - { text: "Discount   {{sale.discount}}", align: right, when: "sale.discount_minor > 0" }
  - { text: "Tax   {{sale.tax}}", align: right, when: "sale.tax_minor > 0" }
  - { text: "Total   {{sale.total}}", align: right, bold: true, size_pt: 14 }
  - { text: "សូមអរគុណ!", align: center }
`
    : sticker
      ? '  - { text: "{{label.index}}/{{label.total}}", align: right }\n'
      : ""
}`;
}
export function starterDesigns(): Design[] {
  return (Object.keys(designNames) as DesignType[]).map((type) => ({
    id: type,
    type,
    name: designNames[type],
    enabled: type === "pos_receipt",
    is_default: type === "pos_receipt",
    ...receiptCopies(type),
    yaml: starterYaml(type),
  }));
}
