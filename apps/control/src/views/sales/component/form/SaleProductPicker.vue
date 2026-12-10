<template>
  <Combobox
    :model-value="line.productId || null"
    :options="choices"
    :loading="loading"
    :filterable="false"
    open-on-focus
    @update:query="query = $event"
    :disabled="disabled"
    :placeholder="t('saleForm.searchProduct')"
    :aria-label="t('saleForm.searchProduct')"
    :empty-text="error || t('saleForm.noProducts')"
    variant="outline"
    size="md"
    class="w-full"
    @update:model-value="select"
  />
  <p v-if="error" class="mb-0 mt-1 text-xs text-ink-red-4" role="alert">
    {{ error }}
  </p>
</template>
<script setup lang="ts">
import Combobox from "../../../../components/DebouncedCombobox.vue";

import type { SaleFormLine } from "../../saleForm";
import { useSaleFormContext } from "../../composables/useSaleForm";
import { useSaleProductSearch } from "../../composables/useSaleProductSearch";
const props = defineProps<{ line: SaleFormLine }>();
const { t, disabled } = useSaleFormContext();
const { query, choices, loading, error, select } = useSaleProductSearch(props);
</script>
