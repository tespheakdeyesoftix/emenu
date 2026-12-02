<template>
  <OperationDetail
    kind="working-days"
    :record-id="workingDayId"
    :open="open"
    @close="$emit('close')"
    @select-shift="$emit('select-shift', $event)"
  />
</template>

<script setup lang="ts">
import OperationDetail from "../../operations/components/OperationDetail.vue";
withDefaults(defineProps<{ workingDayId: string; open?: boolean }>(), {
  open: true,
});
defineEmits<{ close: []; "select-shift": [id: string] }>();
</script>
