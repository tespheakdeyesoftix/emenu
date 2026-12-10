<template>
  <section
    class="min-w-0 rounded-xl border border-outline-gray-2 bg-surface-base p-4 sm:p-5"
    :aria-labelledby="headingId"
  >
    <div class="mb-5 flex items-start gap-3">
      <span
        class="grid size-8 shrink-0 place-items-center rounded-lg bg-surface-gray-2 text-ink-gray-6"
        aria-hidden="true"
      >
        <component :is="icon" :size="17" :stroke-width="1.75" />
      </span>
      <div class="min-w-0 pt-0.5">
        <h3
          :id="headingId"
          class="m-0 text-base font-semibold leading-6 text-ink-gray-9"
        >
          {{ title }}
        </h3>
        <p
          v-if="description"
          class="m-0 mt-1 text-sm leading-5 text-ink-gray-5"
        >
          {{ description }}
        </p>
      </div>
    </div>
    <slot />
  </section>
</template>

<script setup lang="ts">
import { useId, type Component } from "vue";

defineProps<{ title: string; description?: string; icon: Component }>();
const headingId = useId();
</script>
