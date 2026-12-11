<template>
  <section class="card min-w-0 rounded-2xl p-4 sm:p-5">
    <div class="flex items-start gap-3">
      <span
        class="grid size-10 shrink-0 place-items-center rounded-xl bg-teal-50 text-teal-800"
      >
        <component :is="icon" :size="19" aria-hidden="true" />
      </span>
      <div class="min-w-0">
        <h2 class="m-0 text-base font-semibold text-ink-gray-9">{{ title }}</h2>
        <p v-if="description" class="mb-0 mt-1 text-xs text-ink-gray-6">
          {{ description }}
        </p>
      </div>
    </div>
    <dl v-if="rows.length" class="mb-0 mt-4 max-h-72 space-y-3 overflow-y-auto">
      <div
        v-for="row in rows"
        :key="row.id ?? ''"
        class="grid grid-cols-[minmax(0,1fr)_auto] items-center gap-x-3 gap-y-1.5"
      >
        <dt class="break-words text-sm text-ink-gray-7">{{ row.name }}</dt>
        <dd class="m-0 text-sm font-semibold tabular-nums text-ink-gray-9">
          {{ n(row.count) }}
        </dd>
        <dd
          aria-hidden="true"
          class="col-span-2 m-0 h-1.5 overflow-hidden rounded-full bg-surface-gray-2"
        >
          <div
            class="h-full rounded-full bg-teal-500 transition-[width] motion-reduce:transition-none"
            :style="{
              width: `${maxCount ? (100 * row.count) / maxCount : 0}%`,
            }"
          />
        </dd>
      </div>
    </dl>
    <p v-else class="mb-0 mt-4 text-sm text-ink-gray-6">
      {{ t("employee.empty") }}
    </p>
  </section>
</template>

<script setup lang="ts">
import { computed, type Component } from "vue";
import { useI18n } from "vue-i18n";
import type { EmployeeHeadcount } from "../../../../../../shared/employees";

const props = defineProps<{
  title: string;
  description?: string;
  icon: Component;
  rows: (EmployeeHeadcount & { name: string })[];
}>();
const { n, t } = useI18n();
const maxCount = computed(() =>
  props.rows.reduce((max, row) => Math.max(max, row.count), 0),
);
</script>
