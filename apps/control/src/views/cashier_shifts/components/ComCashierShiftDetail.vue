<template>
  <OperationDetail
    kind="cashier-shifts"
    :record-id="cashierShiftId"
    :open="open"
    @close="$emit('close')"
    @select-day="$emit('select-day', $event)"
  />
</template>

<script setup lang="ts">
import OperationDetail from "../../operations/components/OperationDetail.vue";
withDefaults(defineProps<{ cashierShiftId: string; open?: boolean }>(), {
  open: true,
});
defineEmits<{ close: []; "select-day": [id: string] }>();
</script>
