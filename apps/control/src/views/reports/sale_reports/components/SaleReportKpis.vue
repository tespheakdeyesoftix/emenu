<template>
  <section class="grid gap-3 sm:grid-cols-2 xl:grid-cols-4" aria-label="KPI">
    <article
      v-for="metric in metrics"
      :key="metric.key"
      class="kpi-card"
      :class="[
        'kpi-' + metric.accent,
        { 'xl:col-span-2': metric.key === 'total_minor' },
      ]"
    >
      <div class="flex items-center justify-between gap-2">
        <h2 class="m-0 text-xs font-semibold text-slate-600">
          {{ metric.label }}
        </h2>
        <span class="kpi-icon"
          ><Icon :name="metric.icon" class="size-[17px]"
        /></span>
      </div>
      <p
        class="mb-2 mt-3 break-words text-[28px] font-semibold leading-tight tracking-tight text-slate-900 tabular-nums"
      >
        {{ metric.value }}
      </p>
      <p class="m-0 text-[11px] leading-5 text-slate-500">
        {{ metric.description }}
      </p>
    </article>
  </section>
</template>
<script setup lang="ts">
import { Icon } from "frappe-ui";
defineProps<{
  metrics: {
    key: string;
    label: string;
    value: string;
    accent: string;
    icon: string;
    description: string;
  }[];
}>();
</script>
<style scoped>
.kpi-card {
  border: 1px solid #e2e8f0;
  border-radius: 16px;
  padding: 20px;
  background: linear-gradient(125deg, var(--wash), white 75%);
}
.kpi-teal {
  --wash: #f0fdfa;
  --accent: #0f766e;
  --icon-bg: #ccfbf1;
}
.kpi-blue {
  --wash: #eff6ff;
  --accent: #2563eb;
  --icon-bg: #dbeafe;
}
.kpi-violet {
  --wash: #f5f3ff;
  --accent: #7c3aed;
  --icon-bg: #ede9fe;
}
.kpi-amber {
  --wash: #fffbeb;
  --accent: #b45309;
  --icon-bg: #fef3c7;
}
.kpi-icon {
  display: grid;
  place-items: center;
  border-radius: 10px;
  width: 34px;
  height: 34px;
  color: var(--accent);
  background: var(--icon-bg);
}
@media (max-width: 639px) {
  .kpi-card {
    padding: 16px;
  }
}
</style>
