<template>
  <Button
    variant="outline"
    size="lg"
    class="table-plan-card !h-auto !min-h-44 !w-full !whitespace-normal !p-4 !text-left disabled:!opacity-100 disabled:!cursor-default disabled:!bg-surface-white disabled:!text-ink-gray-9"
    :disabled="!table.sales.length"
    :aria-label="label"
    :aria-haspopup="table.sales.length ? 'dialog' : undefined"
    @click="$emit('select')"
  >
    <div class="w-full min-w-0 space-y-3">
      <div class="flex items-start justify-between gap-2">
        <div class="min-w-0">
          <p class="m-0 truncate text-lg font-semibold">{{ name }}</p>
          <p
            v-if="table.label && table.code !== table.label"
            class="mb-0 mt-0.5 text-xs text-ink-gray-5"
          >
            {{ table.code }}
          </p>
        </div>
        <Badge
          :theme="theme"
          :label="t('tablePlan.statuses.' + table.status)"
        />
      </div>
      <template v-if="table.sales.length">
        <p class="m-0 break-words text-xs text-ink-gray-5">{{ reference }}</p>
        <p class="m-0 break-words text-lg font-semibold tabular-nums">
          {{ total }}
        </p>
        <p class="m-0 truncate text-sm text-ink-gray-6">
          {{ table.sales[0].customer_name }}
        </p>
        <div class="flex flex-wrap gap-x-3 gap-y-1 text-xs text-ink-gray-5">
          <span>{{
            t("tablePlan.billCount", { count: table.sales.length })
          }}</span
          ><span>{{ t("saleDetail.itemCount", { count: items }) }}</span
          ><span>{{ duration }}</span>
        </div>
      </template>
      <p
        v-else-if="table.booking_arrival_at"
        class="m-0 text-sm text-ink-gray-6"
      >
        {{ t("tablePlan.reservation") }} · {{ bookingTime }}
      </p>
      <p v-else class="m-0 py-3 text-sm text-ink-gray-5">
        {{ t("tablePlan.ready") }}
      </p>
      <div
        class="flex items-center justify-between gap-2 border-t border-outline-gray-1 pt-3 text-xs text-ink-gray-6"
      >
        <span>{{
          t("tablePlan.servedCount", { count: table.served_count })
        }}</span
        ><ChevronRight
          v-if="table.sales.length"
          :size="16"
          aria-hidden="true"
        />
      </div>
    </div>
  </Button>
</template>
<script setup lang="ts">
import { Badge, Button } from "frappe-ui";
import { ChevronRight } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import type { TablePlanTable } from "../../../../../../shared/adminTablePlan";
defineProps<{
  table: TablePlanTable;
  name: string;
  label: string;
  total: string;
  reference: string;
  duration: string;
  items: number;
  bookingTime: string;
  theme: "green" | "blue" | "amber" | "violet";
}>();
defineEmits<{ select: [] }>();
const { t } = useI18n();
</script>
<style scoped>
.table-plan-card :deep(.truncate) {
  white-space: normal;
}
.table-plan-card :deep(> span) {
  width: 100%;
}
</style>
