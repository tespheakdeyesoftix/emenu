<template>
  <div
    class="flex flex-col items-center gap-3 overflow-auto rounded-lg bg-surface-gray-2 p-3"
  >
    <div v-if="sticker" class="flex items-center gap-3 text-sm">
      <button
        type="button"
        :aria-label="t('pages.orders.previous')"
        :disabled="index === 1"
        @click="index--"
      >
        ←
      </button>
      {{ index }} / {{ units.length }}
      <button
        type="button"
        :aria-label="t('pages.orders.next')"
        :disabled="index === units.length"
        @click="index++"
      >
        →
      </button>
    </div>
    <article
      class="box-border max-w-full shrink-0 bg-white p-[2mm] leading-snug text-black shadow"
      :style="{
        width: layout.paper_mm + 'mm',
        height: layout.height_mm ? layout.height_mm + 'mm' : undefined,
        overflow: sticker ? 'hidden' : undefined,
        fontSize: layout.size_pt + 'pt',
        fontFamily:
          layout.font === 'Noto Sans Khmer'
            ? '&quot;eMenu Khmer&quot;, sans-serif'
            : layout.font,
      }"
    >
      <ReceiptDesignBlock
        v-for="(block, i) in layout.blocks"
        :key="i"
        :block="block"
        :values="values"
        :format-field="formatField"
        :items="sticker ? [units[index - 1]] : items"
        :payments="payments"
        :voided="voided"
        :logo="printLogoUrl || store.business.logoUrl"
      />
    </article>
  </div>
</template>
<script setup lang="ts">
import { computed, ref } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../stores/admin";
import type { Layout } from "../../receiptDesign";
import {
  saleFields,
  productFields,
  paymentFields,
  contextFields,
  sampleValues,
} from "../../receiptFields";
import ReceiptDesignBlock from "./ReceiptDesignBlock.vue";
import { receiptFieldFormatter } from "../receiptDisplay";
const props = defineProps<{ layout: Layout; printLogoUrl?: string | null }>();
const { t } = useI18n();
const store = useAdminStore();
const index = ref(1);
const sticker = computed(() => props.layout.repeat === "order_quantity");
const product = sampleValues(productFields);
const items: Record<string, string>[] = [
  {
    ...product,
    code: "C01",
    name: "កាហ្វេទឹកដោះគោ",
    portion: "Normal",
    modifiers: "Oat milk",
    note: "Less ice",
    quantity: "2",
    price: "2.50",
    amount: "5.00",
  },
  {
    ...product,
    "product.id": "line_2",
    "product.line_number": "2",
    "product.line_key": "orderline_2",
    "product.product_id": "tea",
    "product.product_code": "T02",
    "product.product_name": "តែបៃតង",
    "product.portion_id": "large",
    "product.portion_name": "Large",
    "product.quantity": "1",
    "product.unit_price_minor": "0",
    "product.subtotal_minor": "0",
    "product.total_minor": "0",
    "product.total_amount": "0",
    "product.tax_1_amount": "0",
    "product.tax_minor": "0",
    "product.total_tax_amount": "0",
    "product.is_free": "true",
    "product.free_reason": "Complimentary tea",
    "product.note": "",
    "product.modifiers_json": "[]",
    code: "T02",
    name: "តែបៃតង",
    portion: "Large",
    modifiers: "",
    note: "",
    quantity: "1",
    price: "0.00",
    amount: "0.00",
  },
];
const tender = sampleValues(paymentFields);
const payments = [
  tender,
  {
    ...tender,
    "payment.id": "pay_2",
    "payment.line_number": "2",
    "payment.entry_type": "change",
    "payment.amount_minor": "-50",
    "payment.amount": "-$0.50",
  },
];
const voided = [
  {
    ...items[0],
    "product.id": "line_3",
    "product.line_number": "3",
    "product.line_key": "orderline_3",
    "product.status": "void",
    "product.void_reason": "Ordered twice",
  },
];
const units = items.flatMap((item) =>
  Array.from({ length: Number(item.quantity) }, () => ({
    ...item,
    quantity: "1",
    amount: item.price,
  })),
);
const values = computed(() => ({
  ...sampleValues(saleFields),
  ...sampleValues(contextFields),
  "business.logo_url": store.business.logoUrl || "",
  "assets.print_logo_url": props.printLogoUrl || "",
  "label.index": String(index.value),
  "label.total": String(units.length),
  ...Object.fromEntries(
    Object.entries(props.layout.business ?? {}).map(([key, value]) => [
      "business." + key,
      value,
    ]),
  ),
}));
const formatField = computed(() =>
  receiptFieldFormatter(values.value, props.layout),
);
</script>
