<template>
  <section
    v-if="total || sales.length"
    class="w-full rounded-lg border border-outline-amber-1 bg-surface-amber-1 p-3"
    role="status"
  >
    <p class="m-0 text-sm font-medium text-ink-amber-4">
      {{
        t("saleForm.duplicateWarning", { number, count: total || sales.length })
      }}
    </p>
    <div class="mt-1 flex flex-wrap items-center gap-1">
      <Button
        v-for="sale in sales.slice(0, 3)"
        :key="sale.id"
        type="button"
        variant="ghost"
        :disabled="disabled"
        :title="sale.id"
        class="max-w-full"
        @click="$emit('select', sale.id)"
      >
        <span class="truncate">{{ billLabel(sale) }}</span
        ><template #suffix><ArrowUpRight :size="13" /></template>
      </Button>
      <Dropdown
        v-if="moreOptions.length"
        :options="moreOptions"
        :disabled="disabled"
      >
        <template #trigger
          ><Button type="button" variant="ghost" :disabled="disabled">{{
            t("saleForm.moreDuplicates", { count: moreOptions.length })
          }}</Button></template
        >
      </Dropdown>
    </div>
  </section>
</template>
<script setup lang="ts">
import { computed } from "vue";
import { Button, Dropdown } from "frappe-ui";
import { ArrowUpRight } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import { formatBusinessDate } from "../../../utils/salesTable";
import type { SaleDocumentMatch } from "../../../../../../shared/saleDocumentNumbers";
const props = withDefaults(
  defineProps<{
    number: string;
    sales: SaleDocumentMatch[];
    total?: number;
    disabled?: boolean;
  }>(),
  { total: 0, disabled: false },
);
const emit = defineEmits<{ select: [id: string] }>();
const { t } = useI18n();
function billLabel(sale: SaleDocumentMatch) {
  return [
    sale.branch_name,
    formatBusinessDate(sale.business_date),
    sale.customer_name,
    "#" + sale.id.slice(-6),
  ]
    .filter(Boolean)
    .join(" · ");
}
const moreOptions = computed(() =>
  props.sales.slice(3).map((sale) => ({
    label: billLabel(sale),
    icon: "lucide-arrow-up-right",
    onClick: () => emit("select", sale.id),
  })),
);
</script>
