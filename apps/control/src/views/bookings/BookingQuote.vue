<script setup lang="ts">
import Combobox from "../../components/DebouncedCombobox.vue";
import { computed, ref, shallowRef, watch } from "vue";

import type {
  BookingCatalogItem,
  QuoteLine,
} from "../../../../../shared/bookingHost";
import {
  formatQuoteMoney,
  quoteAmounts,
} from "../../../../../shared/bookingQuote";
import { groupBookingProducts, productOptions } from "./useBookingQuoteItem";
import BookingQuoteItem from "./BookingQuoteItem.vue";
import BookingQuoteDialog from "./BookingQuoteDialog.vue";
import { useBookingText } from "./bookingLabels";
const props = defineProps<{
  catalog: BookingCatalogItem[];
  disabled: boolean;
}>();
const lines = defineModel<QuoteLine[]>({ required: true });
const { t } = useBookingText();
const pickerVersion = ref(0);
const expandedLine = shallowRef<QuoteLine | null>(null);
const editor = ref<{ index: number | null; original: QuoteLine } | null>(null);
const products = computed(() => groupBookingProducts(props.catalog));
const options = computed(() => productOptions(products.value));
function add(key: unknown) {
  const choice = products.value.get(String(key))?.[0];
  if (!choice || props.disabled) return;
  const { modifierGroups, ...product } = choice;
  editor.value = {
    index: null,
    original: {
      ...product,
      basePrice: product.unitPrice,
      modifiers: [],
      isFree: false,
    },
  };
  pickerVersion.value++;
}
function apply(line: QuoteLine) {
  if (props.disabled || !editor.value) return;
  const index = editor.value.index;
  lines.value =
    index === null
      ? [...lines.value, line]
      : lines.value.map((p, i) => (i === index ? line : p));
  editor.value = null;
}
watch(
  () => props.disabled,
  (disabled) => {
    if (disabled) editor.value = null;
  },
);
const totals = computed(() => {
  const byCurrency = new Map<string, number>();
  for (const line of lines.value) {
    const amounts = quoteAmounts(line);
    if (!amounts) return "—";
    byCurrency.set(
      line.currency,
      (byCurrency.get(line.currency) || 0) + amounts.total,
    );
  }
  return Array.from(byCurrency, ([currency, amount]) =>
    formatQuoteMoney(amount, currency),
  ).join(" · ");
});
</script>
<template>
  <section class="grid gap-3 pb-2">
    <Combobox
      v-if="!disabled"
      :key="pickerVersion"
      :model-value="null"
      :options="options"
      open-on-focus
      variant="outline"
      size="lg"
      :label="t('Add product', 'បន្ថែមផលិតផល')"
      :placeholder="t('Search by product or menu', 'ស្វែងរកផលិតផល ឬម៉ឺនុយ')"
      :empty-text="t('No matching products', 'រកមិនឃើញផលិតផល')"
      @update:model-value="add"
    />
    <div
      v-if="lines.length"
      role="region"
      tabindex="0"
      :aria-label="t('Menu selections', 'ជម្រើសម៉ឺនុយ')"
      class="min-w-0 max-h-[min(22rem,45dvh)] overflow-y-auto rounded-6 border border-outline-gray-2 divide-y divide-outline-gray-2 focus-visible:outline-offset-2"
    >
      <BookingQuoteItem
        v-for="(line, index) in lines"
        :key="index"
        :line="line"
        :disabled="disabled"
        :expanded="expandedLine === line"
        @toggle="expandedLine = expandedLine === line ? null : line"
        @edit="editor = { index, original: line }"
        @remove="lines = lines.filter((_, i) => i !== index)"
      />
    </div>
    <p
      v-if="lines.length"
      class="m-0 flex justify-between gap-3 text-base-semibold"
    >
      <span>{{ t("Quoted total", "តម្លៃសរុប") }}</span>{{ totals }}
    </p>
    <BookingQuoteDialog
      v-if="editor && !disabled"
      :original="editor.original"
      :catalog="catalog"
      :editing="editor.index !== null"
      @apply="apply"
      @close="editor = null"
    />
  </section>
</template>
