<template>
  <dl
    class="m-0 grid gap-x-5 gap-y-4"
    :class="{ 'sm:grid-cols-2': !singleColumn }"
  >
    <div
      v-for="field in fields"
      :key="field.label"
      class="min-w-0"
      :class="{ 'sm:col-span-2': field.wide }"
    >
      <dt class="text-sm-medium text-ink-gray-6">{{ field.label }}</dt>
      <dd
        class="m-0 mt-1 whitespace-pre-wrap break-words text-base text-ink-gray-9"
      >
        {{ field.value || "—" }}
      </dd>
    </div>
  </dl>
</template>

<script setup lang="ts">
defineProps<{
  fields: { label: string; value?: string | null; wide?: boolean }[];
  singleColumn?: boolean;
}>();
</script>
