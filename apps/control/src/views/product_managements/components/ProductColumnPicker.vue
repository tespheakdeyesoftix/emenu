<template>
  <ListColumnPicker
    v-model="model"
    :definitions="definitions"
    :group-labels="{ product: 'nav.products' }"
    :disabled="disabled"
    :reset-keys="defaultProductColumns"
  />
</template>
<script setup lang="ts">
import ListColumnPicker from "../../../components/ListColumnPicker.vue";
import {
  defaultProductColumns,
  productColumnKeys,
  type ProductColumn,
} from "../types";
defineProps<{ disabled?: boolean }>();
const model = defineModel<ProductColumn[]>({ required: true });
const definitions = productColumnKeys.map((key) => ({
  key,
  label: "productManagement.columns." + key,
  group: "product",
}));
</script>
