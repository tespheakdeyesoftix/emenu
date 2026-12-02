<template>
  <div class="space-y-4">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <span class="text-sm text-ink-gray-5">{{
        t("sales.columnCount", {
          selected: model.length,
          total: saleColumnDefinitions.length,
        })
      }}</span>
      <div class="flex flex-wrap gap-1">
        <Button
          variant="ghost"
          :disabled="disabled || model.length === saleColumnDefinitions.length"
          @click="selectAll"
          >{{ t("sales.selectAllColumns") }}</Button
        >
        <Button
          variant="ghost"
          :disabled="disabled"
          @click="model = [...resetKeys]"
          >{{ t(resetLabel) }}</Button
        >
      </div>
    </div>
    <TabButtons
      v-model="view"
      :aria-label="t('sales.columnSettings')"
      :options="[
        { label: t('sales.chooseColumns'), value: 'visibility' },
        { label: t('sales.columnOrder'), value: 'order' },
      ]"
    />
    <div v-if="view === 'order'" class="space-y-3">
      <p class="m-0 text-sm text-ink-gray-5">
        {{ t("sales.columnOrderHelp") }}
      </p>
      <SortableProductList
        v-model="orderedColumns"
        :label="t('sales.columnOrder')"
        :disabled="disabled"
        row-class="!flex min-h-12 items-center gap-2 !px-2 !py-1.5"
        class="max-h-[50vh] overflow-y-auto overscroll-contain rounded-xl border border-outline-gray-1"
      >
        <template #item="{ product: column, index }">
          <Button
            variant="ghost"
            size="lg"
            data-sort-handle
            class="shrink-0 cursor-grab touch-none"
            :disabled="disabled"
            :aria-label="t('menus.reorderNamed', { name: t(column.label) })"
            @keydown.up.prevent="move(column.key, -1)"
            @keydown.down.prevent="move(column.key, 1)"
            ><template #icon><GripVertical :size="16" /></template
          ></Button>
          <span
            class="w-6 shrink-0 text-center text-xs tabular-nums text-ink-gray-5"
            >{{ index + 1 }}</span
          >
          <span class="min-w-0 flex-1 break-words text-sm">{{
            t(column.label)
          }}</span>
          <div class="flex shrink-0 items-center gap-1">
            <Button
              variant="ghost"
              size="lg"
              :disabled="disabled || index === 0"
              :aria-label="t('menus.moveUp', { name: t(column.label) })"
              :title="t('menus.moveUp', { name: t(column.label) })"
              @click="move(column.key, -1)"
              ><template #icon><ArrowUp :size="16" /></template
            ></Button>
            <Button
              variant="ghost"
              size="lg"
              :disabled="disabled || index === orderedColumns.length - 1"
              :aria-label="t('menus.moveDown', { name: t(column.label) })"
              :title="t('menus.moveDown', { name: t(column.label) })"
              @click="move(column.key, 1)"
              ><template #icon><ArrowDown :size="16" /></template
            ></Button>
          </div>
        </template>
      </SortableProductList>
    </div>
    <div v-else class="grid gap-4 sm:grid-cols-2">
      <fieldset
        v-for="group in groups"
        :key="group"
        :disabled="disabled"
        class="min-w-0 rounded-xl border border-outline-gray-1 p-4"
      >
        <legend class="px-1 text-base-semibold text-ink-gray-9">
          {{ t("sales.columnGroups." + group) }}
        </legend>
        <div class="space-y-2.5 pt-1">
          <Checkbox
            v-for="column in saleColumnDefinitions.filter(
              (item) => item.group === group,
            )"
            :key="column.key"
            class="!flex w-full"
            :label="t(column.label)"
            :model-value="model.includes(column.key)"
            :disabled="
              disabled || (model.length === 1 && model.includes(column.key))
            "
            @update:model-value="toggle(column.key, Boolean($event))"
          />
        </div>
      </fieldset>
    </div>
  </div>
</template>
<script setup lang="ts">
import { Button, Checkbox, TabButtons } from "frappe-ui";
import { useI18n } from "vue-i18n";
import { ArrowUp, ArrowDown, GripVertical } from "lucide-vue-next";
import SortableProductList from "../../../components/SortableProductList.vue";
import {
  defaultSaleColumns,
  saleColumnDefinitions,
  type SaleColumnKey,
} from "../../../utils/salesTable";
import { useSalesColumnPicker } from "../composables/useSalesControls";
const { t } = useI18n();
const model = defineModel<SaleColumnKey[]>({ required: true });
withDefaults(
  defineProps<{
    disabled?: boolean;
    resetKeys?: SaleColumnKey[];
    resetLabel?: string;
  }>(),
  {
    resetKeys: () => [...defaultSaleColumns],
    resetLabel: "sales.resetColumns",
  },
);
const { groups, view, orderedColumns, toggle, move, selectAll } =
  useSalesColumnPicker(model);
</script>
