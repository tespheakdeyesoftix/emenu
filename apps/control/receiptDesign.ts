import { parseDocument } from "yaml";
import {
  parseReceiptCondition,
  type ReceiptCondition,
} from "./receiptCondition";
import { validateReceiptFormat, type ReceiptFormats } from "./receiptFormats";
import {
  saleFields,
  productFields,
  paymentFields,
  contextFields,
} from "./receiptFields";

export const maxReceiptYamlLength = 16000;
export const designTypes = ["pos_receipt", "kot", "label_sticker"] as const;
export type DesignType = (typeof designTypes)[number];
export type Design = {
  id: string;
  name: string;
  type: DesignType;
  enabled: boolean;
  is_default: boolean;
  print_copies: number;
  request_bill_copies?: number;
  close_sale_copies?: number;
  yaml: string;
};
export function receiptCopies(type: DesignType, source: Partial<Design> = {}) {
  const copies = source.print_copies ?? 1;
  if (type !== "pos_receipt") return { print_copies: copies };
  const closeCopies = source.close_sale_copies ?? copies;
  return {
    print_copies: closeCopies,
    request_bill_copies: source.request_bill_copies ?? copies,
    close_sale_copies: closeCopies,
  };
}
export type DesignSet = {
  revision: number;
  templates: Design[];
  can_edit: boolean;
  assets?: { print_logo_url?: string | null };
};
export const fonts = ["Noto Sans Khmer", "Battambang", "sans-serif"] as const;
export const descriptionFields = [
  "code",
  "name",
  "modifiers",
  "portion",
  "note",
] as const;
export const columns = ["description", "quantity", "price", "amount"] as const;
const tokens = [...saleFields, ...contextFields].map((f) => f.path);
const productPaths = productFields.map((f) => f.path);
const paymentPaths = paymentFields.map((f) => f.path);
const sources = ["products", "voided_products", "payments"] as const;
type RowSource = (typeof sources)[number];

type Align = "left" | "center" | "right";
export const businessFields = [
  "name_km",
  "name_en",
  "contact",
  "vattin",
] as const;
type BusinessText = Partial<Record<(typeof businessFields)[number], string>>;
export type DescriptionPart = { inline?: boolean; bold?: boolean } & (
  | { field: string; prefix?: string; hide_if?: string }
  | { text: string; when?: "is_free" }
);
type TableHeader = { underline?: boolean; background?: string; color?: string };
type Style = {
  when?: ReceiptCondition;
  when_present?: (typeof tokens)[number];
  align?: Align;
  size_pt?: number;
  font?: (typeof fonts)[number];
  bold?: boolean;
};
export type Block = Style &
  (
    | { text: string }
    | { logo_mm: number }
    | { columns: Block[][]; widths: number[] }
    | { each: RowSource; blocks: Block[] }
    | { payments: TableColumn[]; header?: TableHeader }
    | {
        items: TableColumn[];
        header?: TableHeader;
        description: DescriptionPart[];
      }
    | { divider: true }
  );
type TableColumn = { field: string; label: string; width: number };
export type Layout = ReceiptFormats & {
  version: 1;
  business?: BusinessText;
  paper_mm: number;
  height_mm?: number;
  font: (typeof fonts)[number];
  size_pt: number;
  repeat?: "order_quantity";
  blocks: Block[];
};

function fail(message: string): never {
  throw new Error(message);
}
function record(v: unknown, allowed: string[]): Record<string, unknown> {
  if (!v || typeof v !== "object" || Array.isArray(v))
    fail("Expected a mapping.");
  for (const key of Object.keys(v))
    if (!allowed.includes(key)) fail("Unknown setting: " + key);
  return v as Record<string, unknown>;
}
function list(v: unknown, max: number): unknown[] {
  if (!Array.isArray(v) || !v.length || v.length > max)
    fail("Expected a list with 1–" + max + " entries.");
  return v;
}
function range(v: unknown, min: number, max: number): number {
  if (typeof v !== "number" || !Number.isFinite(v) || v < min || v > max)
    fail("Expected a number between " + min + " and " + max + ".");
  return v;
}
function str(v: unknown, max: number): string {
  if (typeof v !== "string" || v.length > max)
    fail("Expected text up to " + max + " characters.");
  return v;
}
function option<T extends string>(v: unknown, choices: readonly T[]): T {
  if (!choices.includes(v as T)) fail("Expected one of: " + choices.join(", "));
  return v as T;
}
function flag(v: unknown): boolean {
  if (typeof v !== "boolean") fail("Expected true or false.");
  return v;
}
function headerColor(value: unknown): string {
  if (typeof value !== "string" || !/^#[a-f\d]{6}$/i.test(value))
    fail('Use a quoted six-digit hex color, for example "#eeeeee".');
  return value;
}
export function compileDesign(source: string, type: DesignType): Layout {
  if (source.length > maxReceiptYamlLength)
    fail(`Template exceeds ${maxReceiptYamlLength} characters.`);
  const doc = parseDocument(source, { schema: "core", strict: true });
  const problem = doc.errors[0] ?? doc.warnings[0];
  if (problem) fail(problem.message);
  const raw = record(doc.toJS({ maxAliasCount: 0 }), [
    "version",
    "paper_mm",
    "height_mm",
    "font",
    "size_pt",
    "repeat",
    "blocks",
    "business",
    "date_format",
    "currency_format",
  ]);
  if (raw.version !== 1) fail("Expected version: 1.");
  if (
    type !== "label_sticker" &&
    (raw.repeat !== undefined || raw.height_mm !== undefined)
  )
    fail("Only stickers have a fixed height or repeat setting.");
  const business: BusinessText = {};
  if (raw.business !== undefined) {
    const values = record(raw.business, [...businessFields]);
    for (const key of businessFields)
      if (key in values) business[key] = str(values[key], 500);
  }
  let count = 0;
  function textWithFields(value: unknown, allowed: string[], limit: number) {
    const text = str(value, limit);
    const literal = text.replace(/\{\{\s*([\w.]+)\s*\}\}/g, (_, field) => {
      if (!allowed.includes(field))
        fail("Unknown field in this block: " + field);
      if (field.startsWith("label.") && type !== "label_sticker")
        fail("Label counters require a sticker.");
      return "";
    });
    if (/\{\{|\}\}/.test(literal)) fail("Invalid field placeholder.");
    return text;
  }
  function tableColumns(value: unknown, allowed: string[]) {
    const cols = list(value, 12).map((value) => {
      const col = record(value, ["field", "label", "width"]);
      return {
        field: option(col.field, allowed),
        label: str(col.label, 80),
        width: range(col.width, 1, 100),
      };
    });
    if (new Set(cols.map((c) => c.field)).size !== cols.length)
      fail("Table columns must be unique.");
    return cols;
  }
  function block(value: unknown, depth: number, scope?: RowSource): Block {
    if (++count > 100 || depth > 4)
      fail("Layout has too many blocks or levels.");
    const kinds = [
      "text",
      "logo_mm",
      "columns",
      "items",
      "divider",
      "each",
      "payments",
    ];
    const styleKeys = [
      "size_pt",
      "align",
      "bold",
      "font",
      "when_present",
      "when",
    ];
    const row = record(value, [
      ...kinds,
      ...styleKeys,
      "widths",
      "description",
      "header",
      "blocks",
    ]);
    const present = kinds.filter((k) => k in row);
    if (present.length !== 1)
      fail("Choose one block type: " + kinds.join(", "));
    if ("description" in row && "divider" in row)
      fail(
        "Put header: { underline: true } and description inside the items block. Remove the separate divider before description.",
      );
    if (
      ("header" in row && !("items" in row || "payments" in row)) ||
      ("widths" in row && !("columns" in row)) ||
      ("description" in row && !("items" in row)) ||
      ("blocks" in row && !("each" in row))
    )
      fail("Unexpected block option.");
    const style: Style = {};
    const allowed = scope
      ? [...tokens, ...(scope === "payments" ? paymentPaths : productPaths)]
      : tokens;
    if ("when" in row) {
      const condition = parseReceiptCondition(row.when);
      if (!allowed.includes(condition.field))
        fail("Unknown condition field in this block: " + condition.field);
      if (condition.field.startsWith("label.") && type !== "label_sticker")
        fail("Label counters require a sticker.");
      style.when = condition;
    }
    if ("when_present" in row) {
      style.when_present = option(row.when_present, allowed);
      if (style.when_present.startsWith("label.") && type !== "label_sticker")
        fail("Label counters require a sticker.");
    }
    if ("align" in row)
      style.align = option(row.align, ["left", "center", "right"] as const);
    if ("font" in row) style.font = option(row.font, fonts);
    if ("size_pt" in row) style.size_pt = range(row.size_pt, 5, 48);
    if ("bold" in row) style.bold = flag(row.bold);
    if ("text" in row) {
      return { ...style, text: textWithFields(row.text, allowed, 1000) };
    }
    if ("logo_mm" in row)
      return {
        ...style,
        logo_mm: range(row.logo_mm, 3, raw.paper_mm as number),
      };
    if ("divider" in row) {
      if (row.divider !== true) fail("Use divider: true.");
      return { ...style, divider: true };
    }
    if ("columns" in row) {
      const cols = list(row.columns, 4).map((col) =>
        list(col, 20).map((b) => block(b, depth + 1, scope)),
      );
      const widths =
        row.widths === undefined
          ? cols.map(() => 1)
          : list(row.widths, 4).map((w) => range(w, 1, 100));
      if (widths.length !== cols.length) fail("Provide one width per column.");
      return { ...style, columns: cols, widths };
    }
    if (scope)
      fail("Use text, columns, logos or dividers inside a repeated row.");
    if ("each" in row) {
      const each = option(row.each, sources);
      return {
        ...style,
        each,
        blocks: list(row.blocks, 30).map((b) => block(b, depth + 1, each)),
      };
    }
    let header: TableHeader | undefined;
    if (row.header !== undefined) {
      const input = record(row.header, ["underline", "background", "color"]);
      header = {
        ...(input.underline !== undefined && {
          underline: flag(input.underline),
        }),
        ...(input.background !== undefined && {
          background: headerColor(input.background),
        }),
        ...(input.color !== undefined && { color: headerColor(input.color) }),
      };
    }
    const tableStyle = { ...style, ...(header && { header }) };
    if ("payments" in row)
      return {
        ...tableStyle,
        payments: tableColumns(row.payments, paymentPaths),
      };
    const items = tableColumns(row.items, [...columns, ...productPaths]);
    const parts = row.description ?? [];
    if (!Array.isArray(parts) || parts.length > 12)
      fail("Expected up to 12 description fields.");
    const description = parts.map((value): DescriptionPart => {
      const part = record(value, [
        "field",
        "prefix",
        "hide_if",
        "text",
        "when",
        "inline",
        "bold",
      ]);
      const format = {
        ...(part.inline !== undefined && { inline: flag(part.inline) }),
        ...(part.bold !== undefined && { bold: flag(part.bold) }),
      };
      if ("text" in part) {
        if ("field" in part || "prefix" in part || "hide_if" in part)
          fail("A description label cannot also select a product field.");
        return {
          ...format,
          text: textWithFields(part.text, [...tokens, ...productPaths], 1000),
          ...(part.when !== undefined && {
            when: option(part.when, ["is_free"] as const),
          }),
        };
      }
      if ("when" in part) fail("Use when on a description text label.");
      return {
        ...format,
        field: option(part.field, [...descriptionFields, ...productPaths]),
        ...(part.prefix !== undefined && { prefix: str(part.prefix, 80) }),
        ...(part.hide_if !== undefined && { hide_if: str(part.hide_if, 80) }),
      };
    });
    return { ...tableStyle, items, description };
  }
  return {
    version: 1,
    ...(raw.date_format != null && {
      date_format: validateReceiptFormat("date_format", raw.date_format),
    }),
    ...(raw.currency_format != null && {
      currency_format: validateReceiptFormat(
        "currency_format",
        raw.currency_format,
      ),
    }),
    ...(raw.business !== undefined && { business }),
    paper_mm: range(raw.paper_mm, 30, 216),
    font: option(raw.font, fonts),
    size_pt: range(raw.size_pt, 5, 48),
    ...(type === "label_sticker" && {
      height_mm: range(raw.height_mm, 20, 150),
      repeat: option(raw.repeat, ["order_quantity"] as const),
    }),
    blocks: list(raw.blocks, 60).map((b) => block(b, 0)),
  };
}
