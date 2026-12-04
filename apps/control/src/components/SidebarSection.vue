<script setup lang="ts">
import { Button } from "frappe-ui";
import { ChevronDown } from "lucide-vue-next";
defineProps<{
  id: string;
  title: string;
  collapsible: boolean;
  open: boolean;
}>();
defineEmits<{ toggle: [] }>();
</script>
<template>
  <Button
    v-if="collapsible"
    variant="ghost"
    class="!h-9 !w-full !justify-between !px-3 !text-xs !text-ink-gray-6"
    :aria-expanded="open"
    :aria-controls="id"
    @click="$emit('toggle')"
  >
    {{ title }}
    <template #suffix>
      <ChevronDown
        :size="14"
        class="transition-transform"
        :class="{ '-rotate-90': !open }"
        aria-hidden="true"
      />
    </template>
  </Button>
  <div v-if="!collapsible || open" :id="id" class="space-y-1">
    <slot />
  </div>
</template>
