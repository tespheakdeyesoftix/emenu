<template>
  <div
    v-for="field in fields"
    :key="field"
    class="min-w-0"
    :class="inModal ? 'w-full' : 'shrink-0'"
    :style="inModal ? undefined : { width: productFilterWidths[field] + 'px' }"
  >
    <ProductTagPicker
      v-if="field === 'tags'"
      :model-value="model.tagIds"
      filter-mode
      @update:model-value="model = { ...model, tagIds: $event }"
    />
    <Combobox
      v-else-if="
        ['category_id', 'revenue_group', 'menu_id', 'printer_id'].includes(
          field,
        )
      "
      size="lg"
      variant="outline"
      trigger="button"
      class="w-full min-w-0"
      :model-value="textValue(field) || null"
      :options="fieldOptions(field)"
      :label="inModal ? t(productFilterLabels[field]) : undefined"
      :aria-label="t(productFilterLabels[field])"
      :placeholder="fieldOptions(field)[0]?.label"
      :empty-text="t('productManagement.noFilterMatches')"
      :disabled="
        (field === 'printer_id' && model.printer_assignment === 'unassigned') ||
        (field === 'menu_id' && model.menu_assignment === 'unassigned')
      "
      @update:model-value="update(field, String($event ?? ''))"
    />
    <Select
      v-else
      size="lg"
      variant="outline"
      class="w-full min-w-0"
      :model-value="textValue(field)"
      :options="fieldOptions(field)"
      :label="inModal ? t(productFilterLabels[field]) : undefined"
      :aria-label="t(productFilterLabels[field])"
      @update:model-value="update(field, String($event ?? ''))"
    >
      <template v-if="field === 'sort'" #prefix
        ><ArrowDownUp :size="16" aria-hidden="true"
      /></template>
    </Select>
  </div>
</template>
<script setup lang="ts">
import Combobox from "../../../components/DebouncedCombobox.vue";
import { Select } from "frappe-ui";
import { ArrowDownUp } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import ProductTagPicker from "./ProductTagPicker.vue";
import {
  productFilterLabels,
  productFilterWidths,
  type ProductFilterChoices,
  type ProductFilterKey,
} from "../productFilters";
import type { emptyProductFilters } from "../types";
const props = defineProps<{
  fields: ProductFilterKey[];
  choices: ProductFilterChoices;
  inModal?: boolean;
}>();
const model = defineModel<ReturnType<typeof emptyProductFilters>>({
  required: true,
});
const { t } = useI18n();
function fieldOptions(field: ProductFilterKey) {
  return field === "tags" ? [] : props.choices[field];
}
function textValue(field: ProductFilterKey) {
  return field === "tags"
    ? ""
    : field === "sort"
      ? model.value.sort + ":" + model.value.direction
      : model.value[field];
}
function update(field: ProductFilterKey, value: string) {
  if (field === "tags") return;
  if (field === "sort") {
    const [sort, direction] = value.split(":");
    model.value = { ...model.value, sort, direction };
    return;
  }
  model.value = {
    ...model.value,
    [field]: value,
    ...(field === "printer_assignment" && value === "unassigned"
      ? { printer_id: "" }
      : {}),
    ...(field === "menu_assignment" && value === "unassigned"
      ? { menu_id: "" }
      : {}),
  };
}
</script>
