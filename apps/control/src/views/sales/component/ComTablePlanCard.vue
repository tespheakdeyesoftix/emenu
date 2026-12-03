<template>
  <Button
    variant="outline"
    size="lg"
    class="table-plan-card table-plan-tone disabled:!cursor-default disabled:!opacity-100"
    :data-tone="table.status"
    :disabled="!table.sales.length"
    :aria-label="label"
    :title="label"
    :aria-haspopup="table.sales.length ? 'dialog' : undefined"
    @click="$emit('select')"
  >
    <div class="flex h-full w-full min-w-0 flex-col gap-3">
      <div class="flex items-start justify-between gap-2">
        <span class="table-plan-card-icon">
          <ComTablePlanStatusIcon :status="table.status" :size="21" />
        </span>
        <Badge
          :theme="theme"
          size="sm"
          :label="t('tablePlan.statuses.' + table.status)"
        />
      </div>
      <div class="min-w-0">
        <p
          class="m-0 break-words text-lg font-semibold leading-snug text-ink-gray-9"
        >
          {{ name }}
        </p>
        <p
          v-if="table.label && table.code !== table.label"
          class="mb-0 mt-0.5 text-xs text-ink-gray-5"
        >
          {{ table.code }}
        </p>
      </div>
      <template v-if="table.sales.length">
        <p
          class="m-0 break-words text-xl font-semibold tabular-nums text-ink-gray-9"
        >
          {{ total }}
        </p>
        <p class="m-0 truncate text-xs text-ink-gray-6" :title="reference">
          {{ table.sales[0].customer_name || reference }}
        </p>
        <div class="table-plan-card-footer mt-auto">
          <span
            :title="t('tablePlan.billCount', { count: table.sales.length })"
          >
            <ReceiptText :size="13" aria-hidden="true" />
            {{ table.sales.length }}
            <span class="sr-only">{{ t("tablePlan.currentBills") }}</span>
          </span>
          <span :title="t('saleDetail.itemCount', { count: items })">
            <UtensilsCrossed :size="13" aria-hidden="true" />
            {{ items }}
            <span class="sr-only">{{
              t("saleDetail.itemCount", { count: items })
            }}</span>
          </span>
          <span v-if="duration" class="ml-auto">
            <Clock3 :size="13" aria-hidden="true" />{{ duration }}
          </span>
          <ChevronRight :size="14" class="shrink-0" aria-hidden="true" />
        </div>
      </template>
      <div
        v-else-if="table.booking_arrival_at"
        class="table-plan-card-footer mt-auto"
      >
        <span> <Clock3 :size="14" aria-hidden="true" />{{ bookingTime }} </span>
        <span
          v-if="table.booking_pax"
          class="ml-auto"
          :title="t('tablePlan.guests', { count: table.booking_pax })"
        >
          <Users :size="13" aria-hidden="true" />{{ table.booking_pax }}
        </span>
      </div>
      <span
        v-if="table.served_count"
        class="table-plan-card-served"
        :title="t('tablePlan.servedCount', { count: table.served_count })"
      >
        <CheckCheck :size="12" aria-hidden="true" />{{ table.served_count }}
        <span class="sr-only">{{ t("tablePlan.servedToday") }}</span>
      </span>
    </div>
  </Button>
</template>
<script setup lang="ts">
import { Badge, Button } from "frappe-ui";
import {
  CheckCheck,
  ChevronRight,
  Clock3,
  ReceiptText,
  Users,
  UtensilsCrossed,
} from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import type { TablePlanTable } from "../../../../../../shared/adminTablePlan";
import ComTablePlanStatusIcon from "./ComTablePlanStatusIcon.vue";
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
.table-plan-card {
  position: relative;
  width: 100% !important;
  height: auto !important;
  min-height: 142px;
  padding: 16px !important;
  text-align: left !important;
  white-space: normal !important;
  align-items: stretch !important;
  border: 1px solid var(--plan-border) !important;
  border-radius: 14px !important;
  background: linear-gradient(
    145deg,
    var(--plan-wash),
    var(--surface-base) 85%
  ) !important;
  color: var(--plan-ink) !important;
  box-shadow: 0 2px 4px #0f172a03;
  transition:
    border-color 150ms,
    box-shadow 150ms;
}
.table-plan-card:not(:disabled):hover {
  border-color: var(--plan-accent) !important;
  box-shadow: 0 4px 14px #0f172a0d;
}
.table-plan-card :deep(> span) {
  display: flex;
  width: 100%;
  white-space: normal;
}
.table-plan-card-icon {
  display: grid;
  width: 36px;
  height: 36px;
  flex-shrink: 0;
  place-items: center;
  border-radius: 11px;
  background: var(--plan-icon);
  color: var(--plan-accent);
}
.table-plan-card-footer {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px 12px;
  border-top: 1px solid var(--plan-border);
  padding-top: 10px;
  font-size: 11px;
  line-height: 1.5;
  color: var(--ink-gray-6);
}
.table-plan-card-footer > span,
.table-plan-card-served {
  display: inline-flex;
  align-items: center;
  gap: 4px;
}
.table-plan-card-served {
  position: absolute;
  bottom: 15px;
  right: 16px;
  padding: 2px 5px;
  border-radius: 5px;
  background: var(--plan-icon);
  color: var(--plan-ink);
  font-size: 10px;
  line-height: 1.4;
}
.table-plan-card:has(.table-plan-card-served) .table-plan-card-footer {
  padding-right: 32px;
}
@media (prefers-reduced-motion: reduce) {
  .table-plan-card {
    transition: none;
  }
}
</style>
