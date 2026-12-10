<script setup lang="ts">
import Combobox from "../../components/DebouncedCombobox.vue";
import { ref } from "vue";
import { Alert, Button, Checkbox, MultiSelect, Select, TextInput } from "frappe-ui";
import ModalPanel from "../../components/ModalPanel.vue";
import type {
  BookingCatalogItem,
  QuoteLine,
} from "../../../../../shared/bookingHost";
import { productKey, useBookingQuoteItem } from "./useBookingQuoteItem";
import { useBookingText } from "./bookingLabels";

const props = defineProps<{
  original: QuoteLine;
  catalog: BookingCatalogItem[];
  editing: boolean;
}>();
const emit = defineEmits<{ close: []; apply: [line: QuoteLine] }>();
const { t } = useBookingText();
const {
  draft,
  quantity,
  price,
  discountType,
  discount,
  products,
  choice,
  portionOptions,
  factor,
  selectProduct,
  selectPortion,
  selected,
  setModifiers,
  options,
  money,
  result,
} = useBookingQuoteItem(props);
const attempted = ref(false);
function apply() {
  attempted.value = true;
  if (result.value.line) emit("apply", result.value.line);
}
</script>
<template>
  <ModalPanel
    open
    :title="
      editing ? t('Edit item', 'កែប្រែមុខទំនិញ') : t('Add item', 'បន្ថែមមុខទំនិញ')
    "
    @close="emit('close')"
  >
    <form
      id="booking-quote-item-form"
      class="grid gap-5"
      @submit.prevent.stop="apply"
    >
      <section class="grid gap-3">
        <Combobox
          :model-value="productKey(draft)"
          :options="products"
          open-on-focus
          variant="outline"
          :label="t('Product', 'ផលិតផល')"
          @update:model-value="selectProduct"
        />
        <p
          v-if="draft.productCode || draft.unit"
          class="m-0 text-sm text-ink-gray-6"
        >
          {{ [draft.productCode, draft.unit].filter(Boolean).join(" · ") }}
        </p>
        <Select
          :model-value="draft.portionId"
          :label="t('Portion', 'ទំហំ')"
          :options="portionOptions"
          :disabled="portionOptions.length < 2"
          @update:model-value="selectPortion(String($event))"
        />
        <div v-for="group in choice?.modifierGroups" :key="group.id">
          <MultiSelect
            v-if="group.multiple"
            :model-value="selected(group.id)"
            :label="group.name + (group.required ? ' *' : '')"
            :options="options(group)"
            @update:model-value="setModifiers(group, $event.map(String))"
          />
          <Select
            v-else
            :model-value="selected(group.id)[0] || ''"
            :label="group.name + (group.required ? ' *' : '')"
            :options="[
              { value: '', label: t('Choose an option', 'ជ្រើសរើសជម្រើស') },
              ...options(group),
            ]"
            @update:model-value="setModifiers(group, [String($event)])"
          />
        </div>
        <p
          v-if="!choice && draft.modifiers?.length"
          class="m-0 text-sm text-ink-gray-7"
        >
          {{ draft.modifiers.map((m) => m.name).join(" · ") }}
        </p>
      </section>
      <section class="grid gap-3 border-t border-outline-gray-2 pt-4">
        <div class="flex items-center justify-between gap-3">
          <h3 class="text-base-semibold">{{ t("Pricing", "តម្លៃ") }}</h3>
          <Checkbox v-model="draft.isFree" :label="t('Free item', 'ឥតគិតថ្លៃ')" />
        </div>
        <div class="grid grid-cols-2 gap-3">
          <TextInput
            type="number"
            min="0.001"
            max="999"
            step="0.001"
            required
            :model-value="quantity"
            :label="t('Quantity', 'ចំនួន')"
            @update:model-value="quantity = String($event ?? '')"
          />
          <TextInput
            type="number"
            min="0"
            step="0.01"
            :model-value="price"
            :disabled="!!draft.isFree"
            :label="
              t('Base unit price', 'តម្លៃឯកតាដើម') + ' (' + draft.currency + ')'
            "
            @update:model-value="price = String($event ?? '')"
          />
        </div>
        <p class="m-0 text-sm text-ink-gray-6">
          {{ t("Menu price", "តម្លៃម៉ឺនុយ") }} ·
          {{ money(draft.basePrice ?? draft.unitPrice) }}
        </p>
        <div v-if="!draft.isFree" class="grid grid-cols-2 gap-3">
          <Select
            v-model="discountType"
            :label="t('Discount', 'បញ្ចុះតម្លៃ')"
            :options="[
              { value: 'none', label: t('None', 'គ្មាន') },
              { value: 'percent', label: t('Percentage', 'ភាគរយ') },
              { value: 'fixed', label: t('Fixed amount', 'ចំនួនទឹកប្រាក់') },
            ]"
          />
          <TextInput
            v-if="discountType !== 'none'"
            type="number"
            required
            min="0"
            :max="discountType === 'percent' ? 100 : undefined"
            :step="discountType === 'percent' ? 0.01 : 1 / factor"
            :model-value="discount"
            :label="
              discountType === 'percent'
                ? t('Discount (%)', 'បញ្ចុះតម្លៃ (%)')
                : t('Amount', 'ចំនួនទឹកប្រាក់') + ' (' + draft.currency + ')'
            "
            @update:model-value="discount = String($event ?? '')"
          />
        </div>
        <TextInput
          v-model="draft.note"
          maxlength="300"
          :label="t('Item note', 'កំណត់សម្គាល់មុខម្ហូប')"
        />
        <dl
          v-if="result.amounts"
          class="grid grid-cols-2 gap-y-1 rounded-6 bg-surface-gray-1 p-3 text-sm"
        >
          <dt>{{ t("Subtotal", "សរុបរង") }}</dt>
          <dd class="text-right">{{ money(result.amounts.gross) }}</dd>
          <template v-if="result.amounts.discount">
            <dt>{{ t("Discount", "បញ្ចុះតម្លៃ") }}</dt>
            <dd class="text-right">−{{ money(result.amounts.discount) }}</dd>
          </template>
          <dt class="font-semibold">{{ t("Item total", "សរុបមុខទំនិញ") }}</dt>
          <dd class="text-right font-semibold">
            {{ money(result.amounts.total) }}
          </dd>
        </dl>
        <Alert
          v-if="attempted && result.error"
          theme="red"
          role="alert"
          :title="result.error"
        />
      </section>
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button
          type="button"
          :label="t('Cancel', 'បោះបង់')"
          @click="emit('close')"
        />
        <Button
          type="submit"
          form="booking-quote-item-form"
          theme="blue"
          variant="solid"
          :label="
            editing
              ? t('Apply changes', 'អនុវត្តការកែប្រែ')
              : t('Add item', 'បន្ថែមមុខទំនិញ')
          "
        />
      </div>
    </template>
  </ModalPanel>
</template>
