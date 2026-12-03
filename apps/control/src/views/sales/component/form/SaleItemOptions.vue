<template>
  <div class="space-y-4">
    <fieldset
      v-for="group in line.product?.modifier_groups || []"
      :key="group.id"
      class="m-0 min-w-0 space-y-2 rounded-lg border border-outline-gray-1 p-4"
    >
      <legend class="px-1 text-sm font-medium text-ink-gray-7">
        {{ localized(group) }}{{ group.required ? " *" : "" }}
      </legend>
      <Checkbox
        v-for="option in group.options"
        :key="option.id"
        :model-value="line.modifierIds.includes(option.id)"
        :label="
          [
            localized(option),
            option.price_minor ? money(option.price_minor) : '',
          ]
            .filter(Boolean)
            .join(' · ')
        "
        @update:model-value="
          toggleModifier(line, group, option.id, Boolean($event))
        "
      />
    </fieldset>
  </div>
</template>
<script setup lang="ts">
import { Checkbox } from "frappe-ui";
import type { SaleFormLine } from "../../saleForm";
import { useSaleFormContext } from "../../composables/useSaleForm";
defineProps<{ line: SaleFormLine }>();
const { localized, money, toggleModifier } = useSaleFormContext();
</script>
