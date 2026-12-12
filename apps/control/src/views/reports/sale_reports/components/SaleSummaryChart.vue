<template>
  <section
    class="rounded-2xl border border-slate-200 bg-white p-5 sm:p-6"
    :aria-label="title"
  >
    <div class="mb-6 flex flex-wrap items-start justify-between gap-4">
      <div>
        <h2 class="m-0 text-base font-semibold text-slate-900">
          {{ title }}
        </h2>
        <p class="mb-0 mt-1 text-sm text-slate-500">
          {{ subtitle || t("saleSummary.chartIntervals." + interval) }}
        </p>
      </div>
      <div class="flex max-w-full flex-wrap items-center gap-3">
        <Popover>
          <template #trigger>
            <Button variant="outline" icon-left="lucide-chart-no-axes-combined"
              >{{ t("saleSummary.chartMetrics") }} ({{
                selectedMetrics.length
              }})</Button
            >
          </template>
          <div class="grid max-h-[65dvh] min-w-56 gap-3 overflow-auto p-3">
            <p class="m-0 text-sm font-semibold">
              {{ t("saleSummary.chartMetrics") }}
            </p>
            <Checkbox
              v-for="option in metricOptions"
              :key="option.value"
              :model-value="selectedMetrics.includes(option.value)"
              :label="option.label"
              @update:model-value="
                $emit('metric', option.value, Boolean($event))
              "
            />
          </div>
        </Popover>
        <Switch
          v-model="showValues"
          :label="t('saleSummary.showValues')"
          size="sm"
        />
        <Select
          v-model="chartType"
          :options="typeOptions"
          :aria-label="t('saleSummary.chartType')"
          size="md"
          variant="outline"
          class="min-w-28"
        />
        <Button
          :id="dataTriggerId"
          variant="ghost"
          icon="lucide-table-2"
          :aria-label="t('saleSummary.chartData')"
          aria-haspopup="dialog"
          :aria-expanded="showData"
          @click="showData = true"
        />
      </div>
    </div>
    <div class="h-64">
      <component
        v-if="selectedMetrics.length"
        :is="charts[chartType]"
        :data="rows"
        x="label"
        v-bind="{
          ...config,
          ...(chartType === 'bar'
            ? {}
            : { smooth: false, showDataPoints: rows.length < 3 }),
        }"
        :hidden-series="[]"
        @update:hidden-series="onLegendChange"
        :show-data-labels="showValues"
        :x-axis="{ type: 'category' }"
      />
      <p
        v-else
        role="status"
        class="flex h-full items-center justify-center text-sm text-slate-500"
      >
        {{ t("saleSummary.selectChartMetrics") }}
      </p>
    </div>
    <component
      :is="mobile ? BottomSheet : Dialog"
      v-model:open="showData"
      :title="t('saleSummary.chartData')"
      v-bind="mobile ? {} : { size: 'lg' }"
      @after-leave="$emit('closed')"
    >
      <div
        class="max-h-[60dvh] overflow-auto rounded-lg border border-slate-200"
        :class="{ 'mx-4': mobile }"
        tabindex="0"
        role="region"
        :aria-label="t('saleSummary.chartData')"
        data-no-sheet-drag
      >
        <table class="mobile-record-table w-full text-sm">
          <caption class="sr-only">
            {{
              title
            }}
          </caption>
          <thead class="sticky top-0 bg-slate-50">
            <tr>
              <th class="p-3 text-left">
                {{
                  periodLabel ||
                  ([
                    "hour",
                    "product",
                    "category",
                    "table",
                    "payment_type",
                  ].includes(interval)
                    ? t("saleSummary.groups." + interval)
                    : t("saleSummary.chartPeriod"))
                }}
              </th>
              <th
                v-for="key in selectedMetrics"
                :key="key"
                class="p-3 text-right whitespace-nowrap"
              >
                {{
                  metricOptions.find((option) => option.value === key)?.label ||
                  t("saleSummary.columns." + key)
                }}
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="row in rows"
              :key="row.label"
              class="border-t border-slate-100"
            >
              <td class="p-3">{{ row.period }}</td>
              <td
                v-for="key in selectedMetrics"
                :key="key"
                :data-label="metricOptions.find(option => option.value === key)?.label || t('saleSummary.columns.' + key)"
                class="p-3 text-right tabular-nums whitespace-nowrap"
              >
                {{ formatMetric(key, row[key] || 0) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <div
        class="flex justify-end pt-4"
        :class="{ 'px-4 pb-[max(1rem,env(safe-area-inset-bottom))]': mobile }"
      >
        <Button variant="outline" @click="showData = false">{{
          t("common.close")
        }}</Button>
      </div>
    </component>
  </section>
</template>
<script setup lang="ts" generic="Metric extends string">
import { defineAsyncComponent } from "vue";
import { useI18n } from "vue-i18n";
import {
  BottomSheet,
  Button,
  Checkbox,
  Dialog,
  Popover,
  Select,
  Switch,
} from "frappe-ui";
import type { AxisChartProps } from "frappe-ui/charts";
import type { SaleSummaryChartType } from "../../../../../../../shared/saleSummaryChart";
const charts = {
  line: defineAsyncComponent(() =>
    import("frappe-ui/charts").then((module) => module.LineChart),
  ),
  bar: defineAsyncComponent(() =>
    import("frappe-ui/charts").then((module) => module.BarChart),
  ),
  area: defineAsyncComponent(() =>
    import("frappe-ui/charts").then((module) => module.AreaChart),
  ),
};
withDefaults(defineProps<{
  rows: ({ label: string; period: string } & Partial<Record<Metric, number>>)[];
  interval: string;
  title?: string;
  subtitle?: string;
  periodLabel?: string;
  dataTriggerId?: string;
  config: Pick<AxisChartProps, "y" | "y2" | "yAxis" | "y2Axis" | "seriesConfig">;
  selectedMetrics: Metric[];
  metricOptions: {
    value: Metric;
    label: string;
    color: string;
  }[];
  formatMetric: (key: Metric, value: number) => string;
  mobile: boolean;
  typeOptions: { value: SaleSummaryChartType; label: string }[];
}>(), { dataTriggerId: "sale-summary-chart-data-trigger" });
const chartType = defineModel<SaleSummaryChartType>("chartType", {
  required: true,
});
const showData = defineModel<boolean>("showData", { required: true });
const showValues = defineModel<boolean>("showValues", { required: true });
const emit = defineEmits<{
  closed: [];
  metric: [key: Metric, visible: boolean];
  hideMetrics: [keys: string[]];
}>();
function onLegendChange(keys: unknown) {
  if (Array.isArray(keys)) emit("hideMetrics", keys.map(String));
}
const { t } = useI18n();
</script>
