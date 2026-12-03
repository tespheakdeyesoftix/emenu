<template>
  <Button
    variant="outline"
    class="table-plan-node table-plan-tone disabled:!cursor-default disabled:!opacity-100"
    :class="{
      'table-plan-node-compact': placement.width < 100 || placement.height < 80,
    }"
    :data-tone="table.status"
    :style="placementStyle(placement, layout)"
    :disabled="!table.sales.length"
    :aria-label="label"
    :title="label"
    :aria-haspopup="table.sales.length ? 'dialog' : undefined"
    @click="$emit('select')"
  >
    <div class="table-plan-node-content">
      <span class="table-plan-node-icon">
        <ComTablePlanStatusIcon :status="table.status" :size="17" />
      </span>
      <span class="table-plan-node-name">{{ table.code || name }}</span>
      <span v-if="table.sales.length" class="table-plan-node-amount">{{
        total
      }}</span>
      <span v-if="table.served_count" class="table-plan-node-served">
        <CheckCheck :size="10" aria-hidden="true" />{{ table.served_count }}
      </span>
    </div>
  </Button>
</template>

<script setup lang="ts">
import { Button } from "frappe-ui";
import { CheckCheck } from "lucide-vue-next";
import type {
  TablePlanLayout,
  TablePlanPlacement,
  TablePlanTable,
} from "../../../../../../shared/adminTablePlan";
import { placementStyle } from "../tablePlan";
import ComTablePlanStatusIcon from "./ComTablePlanStatusIcon.vue";

defineProps<{
  table: TablePlanTable;
  placement: TablePlanPlacement;
  layout: TablePlanLayout;
  label: string;
  name: string;
  total: string;
}>();
defineEmits<{ select: [] }>();
</script>

<style scoped>
.table-plan-node {
  position: absolute !important;
  min-height: 0 !important;
  padding: 5px !important;
  border: 1.5px solid var(--plan-border) !important;
  background: var(--plan-wash) !important;
  color: var(--plan-ink) !important;
  box-shadow:
    0 3px 0 var(--plan-border),
    0 4px 8px #0f172a08;
  transition:
    box-shadow 150ms,
    filter 150ms;
}
.table-plan-node:not([data-tone="available"]) {
  border-color: var(--plan-accent) !important;
  background: var(--plan-ink) !important;
  color: white !important;
  box-shadow:
    0 3px 0 var(--plan-accent),
    0 4px 8px #0f172a12;
}
.table-plan-node:not(:disabled):hover {
  filter: brightness(1.1);
  box-shadow:
    0 0 0 3px var(--plan-border),
    0 4px 8px #0f172a12;
  z-index: 1;
}
.table-plan-node :deep(> span) {
  width: 100%;
  height: 100%;
  white-space: normal;
}
.table-plan-node-content {
  display: flex;
  height: 100%;
  min-width: 0;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 4px;
}
.table-plan-node-icon {
  display: grid;
  width: 26px;
  height: 26px;
  place-items: center;
  border-radius: 8px;
  background: #ffffff24;
}
[data-tone="available"] .table-plan-node-icon {
  background: var(--plan-icon);
  color: var(--plan-accent);
}
.table-plan-node-name {
  max-width: 100%;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  font-size: 13px;
  font-weight: 600;
  line-height: 1.3;
}
.table-plan-node-amount {
  max-width: 100%;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  font-size: 10px;
  font-weight: 500;
  line-height: 1.3;
}
.table-plan-node-served {
  display: inline-flex;
  align-items: center;
  gap: 2px;
  font-size: 9px;
  line-height: 1;
  opacity: 0.8;
}
.table-plan-node-compact .table-plan-node-icon {
  display: none;
}
@media (prefers-reduced-motion: reduce) {
  .table-plan-node {
    transition: none;
  }
}
</style>
