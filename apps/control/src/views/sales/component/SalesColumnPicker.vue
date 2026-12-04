<template>
  <ListColumnPicker
    v-model="model"
    :definitions="saleColumnDefinitions"
    :group-labels="groupLabels"
    :disabled="disabled"
    :reset-keys="resetKeys"
    :reset-label="resetLabel"
  />
</template>

<script setup lang="ts">
import ListColumnPicker from "../../../components/ListColumnPicker.vue";
import {
  defaultSaleColumns,
  saleColumnDefinitions,
  type SaleColumnKey,
} from "../../../utils/salesTable";

const model = defineModel<SaleColumnKey[]>({ required: true });
withDefaults(
  defineProps<{
    disabled?: boolean;
    resetKeys?: SaleColumnKey[];
    resetLabel?: string;
  }>(),
  {
    resetKeys: () => [...defaultSaleColumns],
  },
);
const groupLabels = {
  sale: "sales.columnGroups.sale",
  people: "sales.columnGroups.people",
  amounts: "sales.columnGroups.amounts",
  dates: "sales.columnGroups.dates",
};
</script>
