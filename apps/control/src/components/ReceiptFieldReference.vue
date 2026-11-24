<template>
  <ModalPanel
    :open="true"
    :title="t('receiptDesign.fields')"
    size="large"
    @close="$emit('close')"
  >
    <div class="space-y-4">
      <a :href="guideUrl" target="_blank" rel="noopener" class="inline-block text-sm font-medium underline">{{ t("receiptDesign.completeGuide") }}</a>
      <div class="flex flex-wrap items-end gap-3">
        <label class="min-w-0 grow"
          ><span class="label">{{ t("receiptDesign.search") }}</span>
          <TextInput v-model="query" type="search"
        /></label>
        <label
          ><span class="label">{{ t("receiptDesign.source") }}</span>
          <select
            v-model="section"
            class="rounded border border-outline-gray-2 px-2 py-1 text-sm"
          >
            <option v-for="group in groups" :key="group.id" :value="group.id">
              {{ group.title }}
            </option>
          </select>
        </label>
      </div>
      <p class="text-sm">{{ current.help }}</p>
      <pre class="overflow-x-auto rounded-md bg-surface-gray-2 p-3 text-xs">{{
        current.example
      }}</pre>
      <p class="text-sm">{{ t("receiptDesign.units") }}</p>
      <table class="w-full text-left text-sm">
        <thead>
          <tr>
            <th class="p-2">{{ t("receiptDesign.field") }}</th>
            <th class="p-2">{{ t("receiptDesign.meaning") }}</th>
            <th class="p-2">{{ t("receiptDesign.example") }}</th>
          </tr>
        </thead>
        <tbody>
          <tr
            v-for="f in filtered"
            :key="f.path"
            class="border-t border-outline-gray-2"
          >
            <td class="break-all p-2 font-mono">{{ f.path }}</td>
            <td class="p-2">{{ f.meaning }}</td>
            <td class="max-w-40 break-words p-2">{{ f.example || "—" }}</td>
          </tr>
        </tbody>
      </table>
      <p v-if="!filtered.length" role="status">
        {{ t("receiptDesign.noFields") }}
      </p>
    </div>
  </ModalPanel>
</template>

<script setup lang="ts">
import { computed, ref } from "vue";
import { TextInput } from "frappe-ui";
import { useI18n } from "vue-i18n";
import {
  contextFields,
  paymentFields,
  productFields,
  saleFields,
} from "../../receiptFields";
import ModalPanel from "./ModalPanel.vue";
defineEmits<{ close: [] }>();
const { t } = useI18n();
const guideUrl = import.meta.env.BASE_URL + "receipt-template-guide.html";
const query = ref("");
const section = ref("sale");
const groups = computed(() => [
  {
    id: "sale",
    title: t("receiptDesign.sale"),
    fields: saleFields,
    help: t("receiptDesign.saleHelp"),
    example:
      '- { text: "Bill {{sale.document_number}}" }\n- { text: "{{sale.customer_name}}" }\n- { text: "Discount {{sale.discount}}", when: "sale.discount_minor > 0", align: right }\n- { text: "Tax {{sale.tax}}", when: "sale.tax_minor > 0", align: right }\n- { text: "Total {{sale.total}}", align: right }',
  },
  {
    id: "product",
    title: t("receiptDesign.product"),
    fields: productFields,
    help: t("receiptDesign.productHelp"),
    example:
      '- items:\n    - { field: description, label: "Item", width: 75 }\n    - { field: product.quantity, label: "Qty", width: 25 }\n  header: { underline: true, background: "#eeeeee" }\n  description:\n    - { field: name, inline: true }\n    - { text: "FREE", when: is_free, inline: true, bold: true }\n    - { field: product.free_reason }\n- each: voided_products\n  blocks:\n    - { text: "{{product.product_name}} · {{product.void_reason}}" }',
  },
  {
    id: "payment",
    title: t("receiptDesign.payment"),
    fields: paymentFields,
    help: t("receiptDesign.paymentHelp"),
    example:
      '- payments:\n    - { field: payment.payment_type_name, label: "Method", width: 65 }\n    - { field: payment.amount, label: "Paid", width: 35 }\n- each: payments\n  blocks:\n    - { text: "{{payment.reference}}", when_present: payment.reference }',
  },
  {
    id: "context",
    title: t("receiptDesign.context"),
    fields: contextFields,
    help: t("receiptDesign.contextHelp"),
    example:
      '- { text: "{{profile.branch_name}}" }\n- { text: "{{operator.name}}" }\n- { text: "{{printer.name}}" }',
  },
]);
const current = computed(() =>
  groups.value.find((g) => g.id === section.value)!,
);
const filtered = computed(() => {
  const needle = query.value.trim().toLowerCase();
  return current.value.fields.filter((f) =>
    (f.path + " " + f.meaning).toLowerCase().includes(needle),
  );
});
</script>
