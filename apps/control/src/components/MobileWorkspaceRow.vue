<template>
  <Button
    :route="route"
    :icon-left="icon"
    variant="ghost"
    size="lg"
    class="!h-auto !min-h-12 w-full !justify-start !gap-3 !px-3 !py-2 text-start [&>span.truncate]:min-w-0 [&>span.truncate]:flex-1 [&>span.truncate]:whitespace-normal"
  >
    <span
      class="min-w-0 flex-1 whitespace-normal break-words font-medium leading-snug"
    >
      {{ label }}
    </span>
    <template #suffix>
      <slot name="suffix"
        ><ChevronRight
          aria-hidden="true"
          class="size-4 shrink-0 text-ink-gray-5"
      /></slot>
    </template>
  </Button>
</template>

<script setup lang="ts">
import { Button, type RouteDestination } from "frappe-ui";
import { ChevronRight } from "lucide-vue-next";
import type { Component } from "vue";

defineProps<{
  label: string;
  icon?: string | Component;
  route?: RouteDestination;
}>();
</script>
