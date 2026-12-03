<template>
  <section
    class="overflow-hidden rounded-2xl border border-slate-200 bg-white"
    :aria-label="t('saleAnalytics.result')"
    :aria-busy="busy"
  >
    <div class="flex flex-wrap items-center justify-between gap-3 p-5">
      <div>
        <h2 class="text-base font-semibold">{{ t("saleAnalytics.result") }}</h2>
        <p class="mt-1 text-sm text-slate-500">
          {{ axis("rows") }} × {{ axis("columns") }}
        </p>
      </div>
      <Button
        v-if="!fullscreen"
        id="sale-analytics-expand"
        icon="lucide-maximize-2"
        variant="ghost"
        :aria-label="t('saleSummary.expand')"
        @click="$emit('expand')"
      />
    </div>
    <div
      class="flex flex-wrap items-center justify-between gap-3 border-y border-slate-100 bg-slate-50 p-3"
    >
      <div
        v-for="a in ['rows', 'columns'] as const"
        :key="a"
        class="flex flex-wrap items-center gap-1"
      >
        <span class="mr-1 text-xs font-medium text-slate-500">{{
          t("saleAnalytics." + a)
        }}</span>
        <template v-if="report.layout[a].length > 1">
          <Button
            variant="ghost"
            size="sm"
            :disabled="busy"
            @click="$emit('expandAll', a, true)"
            >{{ t("saleAnalytics.expandAll") }}</Button
          >
          <Button
            variant="ghost"
            size="sm"
            :disabled="busy"
            @click="$emit('expandAll', a, false)"
            >{{ t("saleAnalytics.collapseAll") }}</Button
          >
        </template>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <span class="text-xs text-slate-500">{{
          t("saleSummary.sortBy")
        }}</span>
        <Select
          :model-value="
            report.sort.target === 'label'
              ? 'label'
              : report.sort.target === 'total'
                ? 'total'
                : report.sort.columnKey
          "
          :options="sortTargets"
          :aria-label="t('saleSummary.sortBy')"
          :disabled="busy"
          @update:model-value="
            sort($event, report.sort.measure, report.sort.direction)
          "
        />
        <Select
          :model-value="report.sort.measure"
          :options="metrics"
          :aria-label="t('saleAnalytics.measure')"
          :disabled="busy || report.sort.target === 'label'"
          @update:model-value="
            sort(
              report.sort.target === 'cell'
                ? report.sort.columnKey
                : report.sort.target,
              $event,
              report.sort.direction,
            )
          "
        />
        <Select
          :model-value="report.sort.direction"
          :options="[
            { value: 'asc', label: t('saleSummary.asc') },
            { value: 'desc', label: t('saleSummary.desc') },
          ]"
          :aria-label="t('saleSummary.direction')"
          :disabled="busy"
          @update:model-value="
            sort(
              report.sort.target === 'cell'
                ? report.sort.columnKey
                : report.sort.target,
              report.sort.measure,
              $event,
            )
          "
        />
      </div>
    </div>
    <div
      v-if="columnWindow.total"
      class="flex flex-wrap items-center justify-between gap-3 border-b border-slate-100 px-4 py-3"
    >
      <div aria-live="polite" class="min-w-0 [overflow-wrap:anywhere]">
        <p class="text-xs font-medium text-slate-700">
          {{ t("saleAnalytics.columnWindow", columnWindow) }}
        </p>
        <p v-if="columnWindow.paged" class="mt-1 text-xs text-slate-500">
          {{ t("saleAnalytics.columnPagingHint") }}
        </p>
      </div>
      <Button
        v-if="columnWindow.paged"
        variant="outline"
        size="sm"
        icon-right="lucide-chevrons-right"
        :disabled="busy || columnWindow.isLastPage"
        @click="$emit('page', 'columns', report.pagination.columns.pages)"
        >{{
          columnWindow.endDate
            ? t("saleAnalytics.viewEndDate", { date: columnWindow.endDate })
            : t("saleAnalytics.lastColumns")
        }}</Button
      >
    </div>
    <div
      ref="scrollRegion"
      class="pivot-scroll overflow-auto"
      :class="fullscreen ? 'h-[65dvh]' : 'max-h-[65dvh]'"
      tabindex="0"
      role="region"
      :aria-label="t('saleAnalytics.result')"
      data-no-sheet-drag
    >
      <table class="w-full border-separate border-spacing-0 text-sm">
        <caption class="sr-only">
          {{
            t("saleAnalytics.title")
          }}
          —
          {{
            axis("rows")
          }}
          ×
          {{
            axis("columns")
          }}
        </caption>
        <thead>
          <tr v-for="(row, i) in headers" :key="i">
            <th
              v-if="i === 0"
              :rowspan="headers.length"
              class="pivot-label bg-slate-50 text-left"
            >
              <Button
                variant="ghost"
                size="sm"
                icon-right="lucide-arrow-down-up"
                @click="$emit('sortLabel')"
                >{{ axis("rows") }}</Button
              >
            </th>
            <th
              v-for="h in row"
              :key="h.key"
              :colspan="h.span"
              :rowspan="h.rowSpan"
              class="bg-slate-50 text-right"
            >
              <div class="flex items-center justify-end gap-1">
                <Button
                  v-if="h.toggle"
                  variant="ghost"
                  size="sm"
                  :icon="
                    parentExpanded(h.toggle)
                      ? 'lucide-chevron-down'
                      : 'lucide-chevron-right'
                  "
                  :disabled="busy"
                  :aria-label="
                    t(
                      parentExpanded(h.toggle)
                        ? 'saleAnalytics.collapse'
                        : 'saleAnalytics.expand',
                      { label: h.label },
                    )
                  "
                  :aria-expanded="parentExpanded(h.toggle)"
                  @click="$emit('toggle', 'columns', h.toggle)"
                />
                <Button
                  v-if="h.measure && h.column"
                  variant="ghost"
                  size="sm"
                  :disabled="busy"
                  @click="$emit('sortCell', h.column, h.measure)"
                  >{{ h.label }}
                  <span v-if="isSorted(h.column, h.measure)">{{
                    report.sort.direction === "asc" ? "↑" : "↓"
                  }}</span></Button
                >
                <span v-else>{{ h.label }}</span>
              </div>
            </th>
          </tr>
        </thead>
        <tbody>
          <tr
            v-for="row in report.rows"
            :key="row.key"
            :class="{ 'pivot-subtotal': row.expanded }"
          >
            <th
              scope="row"
              class="pivot-label text-left font-normal"
              :title="label(row)"
            >
              <div
                class="flex items-center gap-1"
                :style="{ paddingLeft: row.level * 16 + 'px' }"
              >
                <Button
                  v-if="row.hasChildren"
                  variant="ghost"
                  size="sm"
                  :icon="
                    row.expanded
                      ? 'lucide-chevron-down'
                      : 'lucide-chevron-right'
                  "
                  :disabled="busy"
                  :aria-expanded="row.expanded"
                  :aria-label="
                    t(
                      row.expanded
                        ? 'saleAnalytics.collapse'
                        : 'saleAnalytics.expand',
                      { label: label(row) },
                    )
                  "
                  @click="$emit('toggle', 'rows', row.key)"
                />
                <span class="whitespace-normal">{{
                  label(row, row.level === 0)
                }}</span>
              </div>
            </th>
            <template v-for="c in columns" :key="c.key">
              <template v-if="report.layout.mode === 'subcolumns'"
                ><td
                  v-for="m in report.layout.measures"
                  :key="m"
                  :class="{ 'bg-teal-50/40': c.key === '__total' }"
                >
                  {{
                    value(
                      c.key === "__total"
                        ? row.totals
                        : report.cells[row.key]?.[c.key],
                      m,
                    )
                  }}
                </td></template
              >
              <td v-else :class="{ 'bg-teal-50/40': c.key === '__total' }">
                <div
                  v-for="m in report.layout.measures"
                  :key="m"
                  class="flex justify-between gap-6 py-0.5"
                >
                  <span class="text-xs text-slate-500">{{
                    metric(m)
                  }}</span><span>{{
                    value(
                      c.key === "__total"
                        ? row.totals
                        : report.cells[row.key]?.[c.key],
                      m,
                    )
                  }}</span>
                </div>
              </td>
            </template>
          </tr>
          <tr v-if="!report.rows.length">
            <td
              :colspan="
                1 +
                columns.length *
                  (report.layout.mode === 'subcolumns'
                    ? report.layout.measures.length
                    : 1)
              "
              class="!py-10 !text-center text-slate-500"
            >
              {{ t("saleSummary.empty") }}
            </td>
          </tr>
        </tbody>
        <tfoot v-if="report.layout.columnTotals">
          <tr>
            <th scope="row" class="pivot-label text-left">
              {{ t("saleAnalytics.columnTotal") }}
            </th>
            <template v-for="c in columns" :key="c.key">
              <template v-if="report.layout.mode === 'subcolumns'"
                ><td v-for="m in report.layout.measures" :key="m">
                  {{
                    value(c.key === "__total" ? report.summary : c.totals, m)
                  }}
                </td></template
              >
              <td v-else>
                <div
                  v-for="m in report.layout.measures"
                  :key="m"
                  class="flex justify-between gap-6 py-0.5"
                >
                  <span class="text-xs text-slate-500">{{
                    metric(m)
                  }}</span><span>{{
                    value(c.key === "__total" ? report.summary : c.totals, m)
                  }}</span>
                </div>
              </td>
            </template>
          </tr>
        </tfoot>
      </table>
    </div>
    <p class="px-4 pt-3 text-xs text-slate-500">
      {{ t("saleAnalytics.totalHint") }}
    </p>
    <div class="flex flex-wrap justify-between gap-4 p-4">
      <div
        v-for="a in ['rows', 'columns'] as const"
        :key="a"
        class="flex flex-wrap items-center gap-2 text-xs text-slate-500"
      >
        <span>{{ t("saleAnalytics." + a) }}</span><Select
          :model-value="String(report.pagination[a].pageSize)"
          :options="
            (a === 'rows' ? [10, 25, 50, 100] : [3, 6, 12]).map((v) => ({
              value: String(v),
              label: String(v),
            }))
          "
          :disabled="busy"
          :aria-label="t('saleAnalytics.' + a + 'PerPage')"
          @update:model-value="$emit('resize', a, Number($event))"
        />
        <span
          >{{ report.pagination[a].page }} / {{ report.pagination[a].pages }} ·
          {{ report.pagination[a].total }}</span
        >
        <Button
          v-if="a === 'columns'"
          icon="lucide-chevrons-left"
          variant="outline"
          :disabled="busy || report.pagination[a].page <= 1"
          :aria-label="t('saleAnalytics.firstColumns')"
          :title="t('saleAnalytics.firstColumns')"
          @click="$emit('page', a, 1)"
        />
        <Button
          icon="lucide-chevron-left"
          variant="outline"
          :disabled="busy || report.pagination[a].page <= 1"
          :aria-label="
            t('saleAnalytics.previous', { axis: t('saleAnalytics.' + a) })
          "
          @click="$emit('page', a, report.pagination[a].page - 1)"
        />
        <Button
          icon="lucide-chevron-right"
          variant="outline"
          :disabled="
            busy || report.pagination[a].page >= report.pagination[a].pages
          "
          :aria-label="
            t('saleAnalytics.next', { axis: t('saleAnalytics.' + a) })
          "
          @click="$emit('page', a, report.pagination[a].page + 1)"
        />
        <Button
          v-if="a === 'columns'"
          icon="lucide-chevrons-right"
          variant="outline"
          :disabled="
            busy || report.pagination[a].page >= report.pagination[a].pages
          "
          :aria-label="t('saleAnalytics.lastColumns')"
          :title="t('saleAnalytics.lastColumns')"
          @click="$emit('page', a, report.pagination[a].pages)"
        />
      </div>
    </div>
  </section>
</template>
<script setup lang="ts">
import { computed, ref, watch } from "vue";
import { Button, Select } from "frappe-ui";
import { useI18n } from "vue-i18n";
import type {
  PivotMeasure,
  PivotReport,
} from "../../../../../../../shared/saleAnalytics";
import {
  pivotDisplayColumns,
  pivotColumnWindow,
  pivotHeaders,
  pivotNodeLabel,
  pivotValue,
  pivotDimensionLabel,
  pivotMeasureLabel,
} from "../services/saleAnalyticsPresentation";
const props = defineProps<{
  report: PivotReport;
  busy: boolean;
  fullscreen?: boolean;
}>();
const emit = defineEmits<{
  expand: [];
  toggle: [axis: "rows" | "columns", key: string];
  expandAll: [axis: "rows" | "columns", value: boolean];
  page: [axis: "rows" | "columns", page: number];
  resize: [axis: "rows" | "columns", size: number];
  sortCell: [column: string, measure: PivotMeasure];
  sortLabel: [];
  sort: [target: string, measure: PivotMeasure, direction: "asc" | "desc"];
}>();
const { t, locale } = useI18n(),
  columns = computed(() => pivotDisplayColumns(props.report)),
  headers = computed(() => pivotHeaders(props.report, t, locale.value));
const columnWindow = computed(() =>
  pivotColumnWindow(props.report, t, locale.value),
);
const scrollRegion = ref<HTMLDivElement>();
watch(
  () =>
    JSON.stringify([
      props.report.columns.map((column) => column.key),
      props.report.layout.measures,
      props.report.layout.mode,
    ]),
  () => {
    if (scrollRegion.value) scrollRegion.value.scrollLeft = 0;
  },
  { flush: "post" },
);
const label = (node: PivotReport["rows"][number], full = true) =>
  pivotNodeLabel(node, t, locale.value, full);
const value = (data: Parameters<typeof pivotValue>[0], m: PivotMeasure) =>
  pivotValue(data, m, props.report.meta.currency, locale.value);
const metric = (m: PivotMeasure) => pivotMeasureLabel(t, m);
const axis = (a: "rows" | "columns") =>
  props.report.layout[a].map((d) => pivotDimensionLabel(t, d)).join(" › ");
const metrics = computed(() =>
  props.report.layout.measures.map((value) => ({
    value,
    label: metric(value),
  })),
);
const sortTargets = computed(() => [
  { value: "label", label: axis("rows") },
  { value: "total", label: t("saleAnalytics.rowTotal") },
  ...props.report.columns.map((n) => ({ value: n.key, label: label(n) })),
]);
const parentExpanded = (key: string) =>
  props.report.columnParents.some((n) => n.key === key && n.expanded);
const isSorted = (c: string, m: PivotMeasure) =>
  props.report.sort.measure === m &&
  (c === "__total"
    ? props.report.sort.target === "total"
    : props.report.sort.target === "cell" && props.report.sort.columnKey === c);
const sort = (target: unknown, measure: unknown, direction: unknown) =>
  emit(
    "sort",
    String(target),
    String(measure) as PivotMeasure,
    String(direction) as "asc" | "desc",
  );
</script>
<style scoped>
.pivot-scroll th,
.pivot-scroll td {
  border-bottom: 1px solid #e2e8f0;
  border-right: 1px solid #f1f5f9;
  padding: 10px 12px;
  min-width: 120px;
  text-align: right;
  white-space: nowrap;
  font-variant-numeric: tabular-nums;
}
.pivot-scroll thead {
  position: sticky;
  top: 0;
  z-index: 20;
}
.pivot-scroll .pivot-label {
  position: sticky;
  left: 0;
  z-index: 10;
  min-width: 210px;
  max-width: 320px;
  background: white;
  text-align: left;
}
.pivot-scroll thead .pivot-label {
  z-index: 30;
  background: #f8fafc;
}
.pivot-scroll tfoot td,
.pivot-scroll tfoot th,
.pivot-scroll .pivot-subtotal td,
.pivot-scroll .pivot-subtotal th {
  background: #f1f5f9;
  font-weight: 600;
}
.pivot-scroll tbody tr:hover td,
.pivot-scroll tbody tr:hover th {
  background: #f0fdfa;
}
.pivot-scroll tfoot {
  position: sticky;
  bottom: 0;
  z-index: 15;
}
</style>
