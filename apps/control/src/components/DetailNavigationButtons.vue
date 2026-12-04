<template>
  <Button
    variant="ghost"
    size="lg"
    icon="lucide-chevron-left"
    class="min-h-10 min-w-10"
    :aria-label="previousLabel"
    :title="previousLabel"
    :disabled="disabled || !canPrevious"
    @click="$emit('previous')"
  />
  <Button
    variant="ghost"
    size="lg"
    icon="lucide-chevron-right"
    class="min-h-10 min-w-10"
    :aria-label="nextLabel"
    :title="nextLabel"
    :disabled="disabled || !canNext"
    @click="$emit('next')"
  />
</template>

<script setup lang="ts">
import { Button } from "frappe-ui";

defineProps<{
  previousLabel: string;
  nextLabel: string;
  canPrevious: boolean;
  canNext: boolean;
  disabled?: boolean;
}>();
defineEmits<{ previous: []; next: [] }>();
</script>
