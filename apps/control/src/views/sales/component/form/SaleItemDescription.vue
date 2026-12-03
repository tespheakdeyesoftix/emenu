<template>
  <div class="flex min-w-0 items-start gap-2">
    <Avatar
      v-if="line.product?.image_url"
      :key="line.product.image_url"
      :image="line.product.image_url"
      :label="line.productName"
      size="2xl"
      shape="square"
      aria-hidden="true"
      class="overflow-hidden bg-surface-gray-2"
    />
    <div class="min-w-0 flex-1">
      <SaleProductPicker :line="line" />
      <div
        v-if="
          line.productCode ||
          line.portionName ||
          line.unit ||
          line.note ||
          line.isFree
        "
        class="mt-1 flex min-w-0 items-center gap-2"
      >
        <span
          class="min-w-0 truncate text-xs text-ink-gray-5"
          :title="
            [line.productCode, line.portionName, line.unit, line.note]
              .filter(Boolean)
              .join(' · ')
          "
        >
          {{
            [line.productCode, line.portionName, line.unit, line.note]
              .filter(Boolean)
              .join(" · ")
          }}
        </span>
        <Badge
          v-if="line.isFree"
          theme="violet"
          :label="t('saleDetail.complimentary')"
        />
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { Avatar, Badge } from "frappe-ui";
import type { SaleFormLine } from "../../saleForm";
import { useSaleFormContext } from "../../composables/useSaleForm";
import SaleProductPicker from "./SaleProductPicker.vue";

defineProps<{ line: SaleFormLine }>();
const { t } = useSaleFormContext();
</script>
