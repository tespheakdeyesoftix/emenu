<template>
  <Button
    :icon-left="icon"
    :aria-label="label"
    class="max-lg:!size-10 max-lg:!gap-0 max-lg:!p-0"
  >
    <span class="hidden lg:inline">{{ label }}</span>
  </Button>
</template>

<script setup lang="ts">
import { Button } from "frappe-ui";
import type { Component } from "vue";

defineProps<{ icon: string | Component; label: string }>();
</script>
