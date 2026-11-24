<template>
  <div v-if="visible" :style="style">
    <div v-if="'text' in block" class="whitespace-pre-line">
      {{ interpolate(block.text) }}
    </div>
    <div v-else-if="'logo_mm' in block">
      <img
        v-if="logo"
        :src="logo"
        alt=""
        class="inline-block max-w-full object-contain"
        :style="{ width: block.logo_mm + 'mm' }"
      />
      <Store
        v-else
        class="inline-block max-w-full"
        :style="{ width: block.logo_mm + 'mm', height: block.logo_mm + 'mm' }"
      />
    </div>
    <div
      v-else-if="'divider' in block"
      class="my-1 border-t border-dashed border-black"
    />
    <div
      v-else-if="'columns' in block"
      class="grid items-start gap-1"
      :style="{
        gridTemplateColumns: block.widths
          .map((w) => 'minmax(0,' + w + 'fr)')
          .join(' '),
      }"
    >
      <div v-for="(column, i) in block.columns" :key="i">
        <ReceiptDesignBlock
          v-for="(child, j) in column"
          :key="j"
          :block="child"
          :values="values"
          :format-field="formatField"
          :items="items"
          :payments="payments"
          :voided="voided"
          :logo="logo"
        />
      </div>
    </div>
    <template v-else-if="'each' in block">
      <div
        v-for="(row, i) in block.each === 'payments'
          ? payments
          : block.each === 'voided_products'
            ? voided
            : items"
        :key="i"
      >
        <ReceiptDesignBlock
          v-for="(child, j) in block.blocks"
          :key="j"
          :block="child"
          :values="{ ...values, ...row }"
          :format-field="formatField"
          :items="items"
          :payments="payments"
          :voided="voided"
          :logo="logo"
        />
      </div>
    </template>
    <table
      v-else
      class="w-full table-fixed border-collapse"
      :style="{ font: 'inherit' }"
    >
      <colgroup>
        <col
          v-for="col in tableCols"
          :key="col.field"
          :style="{
            width: (100 * col.width) / tableWidth + '%',
          }"
        />
      </colgroup>
      <thead>
        <tr>
          <th
            v-for="col in tableCols"
            :key="col.field"
            class="pb-1 align-top"
            :style="headerStyle"
            :class="col.field === 'description' ? 'text-left' : 'text-right'"
          >
            {{ col.label }}
          </th>
        </tr>
      </thead>
      <tbody>
        <tr
          v-for="(item, i) in 'payments' in block ? payments : items"
          :key="i"
        >
          <td
            v-for="col in tableCols"
            :key="col.field"
            class="py-1 align-top"
            :class="col.field === 'description' ? 'text-left' : 'text-right'"
          >
            <template v-if="'items' in block && col.field === 'description'">
              <span
                v-for="(part, i) in descriptionParts(block.description, item)"
                :key="i"
                :class="part.inline ? 'inline' : 'block'"
                :style="{
                  fontWeight:
                    part.bold === undefined ? undefined : part.bold ? 700 : 400,
                }"
                >{{ part.text }}{{ part.inline ? " " : "" }}</span
              >
            </template>
            <template v-else>{{ formatField(col.field, item) }}</template>
          </td>
        </tr>
      </tbody>
    </table>
  </div>
</template>
<script setup lang="ts">
import { computed, type CSSProperties } from "vue";
import { Store } from "lucide-vue-next";
import type { Block, DescriptionPart } from "../../receiptDesign";
import { matchesReceiptCondition } from "../../receiptCondition";
type ReceiptItem = Record<string, string>;
const props = defineProps<{
  block: Block;
  values: Record<string, string>;
  formatField: (key: string, row: ReceiptItem) => string;
  items: ReceiptItem[];
  payments: ReceiptItem[];
  voided: ReceiptItem[];
  logo?: string;
}>();
const visible = computed(() => {
  const { when, when_present } = props.block;
  return (
    (!when_present || props.values[when_present]) &&
    (!when || matchesReceiptCondition(when, props.values[when.field]))
  );
});
const tableCols = computed(() =>
  "items" in props.block
    ? props.block.items
    : "payments" in props.block
      ? props.block.payments
      : [],
);
const tableWidth = computed(() =>
  tableCols.value.reduce((n, c) => n + c.width, 0),
);
const headerStyle = computed<CSSProperties | undefined>(() => {
  const header = "header" in props.block && props.block.header;
  if (header)
    return {
      backgroundColor: header.background,
      color: header.color,
      borderBottom: header.underline ? "1px solid black" : undefined,
    };
});
function descriptionParts(parts: DescriptionPart[], item: ReceiptItem) {
  return parts.flatMap((part) => {
    if ("text" in part)
      return part.when === "is_free" && item["product.is_free"] !== "true"
        ? []
        : [{ ...part, text: interpolate(part.text, item) }];
    const value = item[part.field];
    if (
      !value ||
      value.trim().toLowerCase() === part.hide_if?.trim().toLowerCase()
    )
      return [];
    return [
      {
        inline: part.inline,
        bold: part.bold,
        text: (part.prefix ?? "") + props.formatField(part.field, item),
      },
    ];
  });
}
const style = computed<CSSProperties>(() => ({
  textAlign: props.block.align,
  fontWeight:
    props.block.bold === undefined ? undefined : props.block.bold ? 700 : 400,
  fontFamily:
    props.block.font === "Noto Sans Khmer"
      ? '"eMenu Khmer", sans-serif'
      : props.block.font,
  fontSize: props.block.size_pt ? props.block.size_pt + "pt" : undefined,
  overflowWrap: "anywhere",
}));
const interpolate = (s: string, row: ReceiptItem = {}) =>
  s.replace(/\{\{\s*([\w.]+)\s*\}\}/g, (_, key) =>
    props.formatField(key, Object.hasOwn(row, key) ? row : props.values),
  );
</script>
