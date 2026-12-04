<template>
  <section class="rounded-2xl border border-slate-200 bg-white p-5 sm:p-6">
    <div class="mb-5 flex flex-wrap items-start justify-between gap-4">
      <div>
        <h2 class="text-base font-semibold">
          {{ t("saleAnalytics.chartTitle") }}
        </h2>
        <p class="mt-1 text-sm text-slate-500">
          {{ t("saleAnalytics.chartHint") }}
        </p>
      </div>
      <div class="flex max-w-full flex-wrap items-center gap-2">
        <Select
          v-model="prefs.chartAxis"
          :options="[
            { value: 'auto', label: t('saleAnalytics.autoAxis') },
            { value: 'rows', label: t('saleAnalytics.rows') },
            { value: 'columns', label: t('saleAnalytics.columns') },
          ]"
          :aria-label="t('saleAnalytics.xAxis')"
        />
        <Select
          v-model="prefs.chartMeasure"
          :options="measures.map((m) => ({ value: m, label: metric(m) }))"
          :aria-label="t('saleAnalytics.measure')"
        />
        <Popover
          ><template #trigger
            ><Button variant="outline"
              >{{ t("saleAnalytics.series") }} ({{
                chart.series.length
              }})</Button
            ></template
          >
          <div class="grid max-h-[55dvh] max-w-80 gap-3 overflow-auto p-4">
            <p class="text-xs text-slate-500">
              {{ t("saleAnalytics.seriesHint") }}
            </p>
            <Checkbox
              v-for="s in chart.available"
              :key="s.value"
              :label="s.label"
              :model-value="chart.series.some((c) => c.id === s.value)"
              :disabled="
                (!chart.series.some((c) => c.id === s.value) &&
                  chart.series.length >= 5) ||
                (chart.series.length === 1 && chart.series[0].id === s.value)
              "
              @update:model-value="$emit('series', s.value, Boolean($event))"
            />
          </div>
        </Popover>
        <Switch
          v-model="prefs.chartShowValues"
          :label="t('saleSummary.showValues')"
          size="sm"
        />
        <Select
          v-model="prefs.chartType"
          :options="
            ['line', 'bar', 'area'].map((value) => ({
              value,
              label: t('saleSummary.chartTypes.' + value),
            }))
          "
          :aria-label="t('saleSummary.chartType')"
        />
        <Button
          id="sale-analytics-chart-data"
          icon="lucide-table-2"
          variant="ghost"
          :aria-label="t('saleSummary.chartData')"
          @click="showData = true"
        />
      </div>
    </div>
    <div class="h-72">
      <component
        v-if="chart.rows.length && chart.series.length"
        :is="charts[prefs.chartType]"
        :data="chart.rows"
        x="label"
        :y="chart.series.map((s) => s.key)"
        :series-config="seriesConfig"
        :y-axis="{ format: format, title: metric(prefs.chartMeasure) }"
        :x-axis="{ type: 'category' }"
        :show-data-labels="prefs.chartShowValues"
        :show-data-points="chart.rows.length < 3"
        :smooth="false"
      />
      <p
        v-else
        class="flex h-full items-center justify-center text-sm text-slate-500"
      >
        {{ t("saleSummary.empty") }}
      </p>
    </div>
    <component
      :is="mobile ? BottomSheet : Dialog"
      v-model:open="showData"
      :title="t('saleSummary.chartData')"
      v-bind="mobile ? {} : { size: '2xl' }"
      @after-leave="restoreFocus"
    >
      <div
        class="max-h-[60dvh] overflow-auto"
        :class="{ 'px-4': mobile }"
        data-no-sheet-drag
      >
        <table class="mobile-record-table w-full text-sm">
          <thead class="sticky top-0 bg-slate-50">
            <tr>
              <th class="p-3 text-left">
                {{ t("saleAnalytics." + chart.axis) }}
              </th>
              <th v-for="s in chart.series" :key="s.key" class="p-3 text-right">
                {{ s.label }}
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="row in chart.rows"
              :key="row.label"
              class="border-t border-slate-100"
            >
              <td class="p-3">{{ row.label }}</td>
              <td
                v-for="s in chart.series"
                :key="s.key"
                :data-label="s.label"
                class="p-3 text-right tabular-nums"
              >
                {{
                  row[s.key] === null ? "—" : format(Number(row[s.key] || 0))
                }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <div class="flex justify-end p-4">
        <Button variant="outline" @click="showData = false">{{
          t("common.close")
        }}</Button>
      </div>
    </component>
  </section>
</template>
<script setup lang="ts">
import { computed, defineAsyncComponent, ref } from "vue";
import {
  BottomSheet,
  Button,
  Checkbox,
  Dialog,
  Popover,
  Select,
  Switch,
} from "frappe-ui";
import { useI18n } from "vue-i18n";
import type { PivotMeasure } from "../../../../../../../shared/saleAnalytics";
import type { AnalyticsPreferences } from "../services/saleAnalyticsPreferences";
import {
  pivotChartView,
  pivotMeasureLabel,
  pivotValue,
} from "../services/saleAnalyticsPresentation";
const props = defineProps<{
  chart: ReturnType<typeof pivotChartView>;
  prefs: AnalyticsPreferences;
  measures: PivotMeasure[];
  currency: "USD" | "KHR";
  mobile: boolean;
}>();
defineEmits<{ series: [key: string, visible: boolean] }>();
const { t, locale } = useI18n(),
  showData = ref(false);
const charts = {
  line: defineAsyncComponent(() =>
    import("frappe-ui/charts").then((m) => m.LineChart),
  ),
  bar: defineAsyncComponent(() =>
    import("frappe-ui/charts").then((m) => m.BarChart),
  ),
  area: defineAsyncComponent(() =>
    import("frappe-ui/charts").then((m) => m.AreaChart),
  ),
};
const metric = (m: PivotMeasure) => pivotMeasureLabel(t, m);
const format = (n: number) =>
  pivotValue(
    { [props.prefs.chartMeasure]: n } as any,
    props.prefs.chartMeasure,
    props.currency,
    locale.value,
  );
const seriesConfig = computed(() =>
  Object.fromEntries(
    props.chart.series.map((s) => [
      s.key,
      { label: s.label, color: s.color, format },
    ]),
  ),
);
const restoreFocus = () =>
  document.getElementById("sale-analytics-chart-data")?.focus();
</script>
