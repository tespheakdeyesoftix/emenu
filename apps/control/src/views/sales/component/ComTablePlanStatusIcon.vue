<template>
  <component :is="icons[status]" :size="size" aria-hidden="true" />
</template>

<script setup lang="ts">
import { Armchair, CalendarClock, ReceiptText, Users } from "lucide-vue-next";
import type { TablePlanStatus } from "../../../../../../shared/adminTablePlan";

withDefaults(defineProps<{ status: TablePlanStatus; size?: number }>(), {
  size: 16,
});
const icons = {
  available: Armchair,
  occupied: Users,
  bill_requested: ReceiptText,
  booked: CalendarClock,
};
</script>
