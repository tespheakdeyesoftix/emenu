<template>
  <section
    class="overflow-hidden rounded-2xl border border-slate-200 bg-white"
    :aria-label="title"
  >
    <div
      v-if="!expanded"
      class="flex flex-wrap items-start justify-between gap-4 p-5 sm:p-6"
    >
      <div>
        <div class="flex items-center gap-2">
          <h2 class="m-0 text-base font-semibold text-slate-900">
            {{ title }}
          </h2>
          <span
            class="rounded-full bg-slate-100 px-2 py-1 text-[10px] font-medium text-slate-500"
            >{{
              rowCountLabel ||
              t("saleSummary.rows", { count: report.pagination.total })
            }}</span
          >
        </div>
        <p v-if="help" class="mb-0 mt-1 text-sm text-slate-500">
          {{ help }}
        </p>
      </div>
      <Button
        :id="expandId"
        variant="ghost"
        icon="lucide-expand"
        :aria-label="t('saleSummary.expand')"
        :title="t('saleSummary.expand')"
        aria-haspopup="dialog"
        @click="$emit('expand')"
      />
    </div>
    <div
      class="flex flex-wrap items-center gap-3 border-y border-slate-100 bg-slate-50/70 px-5 py-3"
    >
      <Layers3 v-if="!hideDimension" :size="15" class="text-slate-400" /><span
        v-if="!hideDimension"
        class="rounded-md border border-teal-200 bg-teal-50 px-2.5 py-1 text-xs font-medium text-teal-800"
        >{{ columnLabel("label") }}</span
      >
      <div class="ml-auto flex flex-wrap items-center gap-2">
        <span class="text-xs text-slate-500">{{
          t("saleSummary.sortBy")
        }}</span><Select
          :id="`${expandId}-sort${expanded ? '-expanded' : ''}`"
          v-model="sortBy"
          :aria-label="t('saleSummary.sortBy')"
          :options="sortOptions"
          size="sm"
          variant="outline"
        /><Select
          v-model="sortDir"
          :aria-label="t('saleSummary.direction')"
          :options="[
            { value: 'desc', label: t('saleSummary.desc') },
            { value: 'asc', label: t('saleSummary.asc') },
          ]"
          size="sm"
          variant="outline"
        />
      </div>
    </div>
    <div
      class="overflow-auto"
      :class="
        expanded
          ? 'max-h-[calc(100dvh-22rem)] sm:max-h-[calc(100dvh-17rem)]'
          : 'max-h-[520px]'
      "
      tabindex="0"
      :aria-label="title"
    >
      <table
        class="report-table mobile-record-table"
        :class="{ 'report-table-compact': compact }"
      >
        <caption class="sr-only">
          {{
            reportTitle
          }}
          —
          {{
            columnLabel("label")
          }}
        </caption>
        <thead>
          <tr>
            <th
              v-for="column in columns"
              :key="column.key"
              :class="{
                numeric: ['number', 'money', 'percent'].includes(column.format),
              }"
              :aria-sort="
                !column.sortable
                  ? undefined
                  : report.sort.by === column.key
                    ? report.sort.direction === 'asc'
                      ? 'ascending'
                      : 'descending'
                    : 'none'
              "
            >
              <Button
                v-if="column.sortable"
                variant="ghost"
                size="sm"
                :disabled="loading"
                @click="$emit('sort', column.key)"
              >
                {{ columnLabel(column.key)
                }}<ArrowDown
                  v-if="report.sort.by === column.key"
                  :size="12"
                  :class="{ 'rotate-180': report.sort.direction === 'asc' }"
                /><ArrowDownUp v-else :size="12" class="text-slate-300" />
              </Button>
              <template v-else>{{ columnLabel(column.key) }}</template>
            </th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="row in report.rows" :key="row.id">
            <td
              v-for="column in columns"
              :key="column.key"
              :data-label="columnLabel(column.key)"
              :class="{
                numeric: ['number', 'money', 'percent'].includes(column.format),
                'net-cell': column.key === highlightColumn,
                'font-medium': column.key === 'label',
              }"
            >
              <slot
                v-if="column.key === 'label' && $slots['row-label']"
                name="row-label"
                :row="row"
                :value="cell(row, column.key)"
              />
              <Button
                v-else-if="billLinks && column.key === 'label'"
                variant="ghost"
                size="sm"
                class="!h-auto !min-h-0 !px-0 !py-0 !text-teal-700 hover:underline"
                :disabled="loading"
                :aria-label="
                  t('saleSummary.openBill', { bill: cell(row, column.key) })
                "
                aria-haspopup="dialog"
                @click="$emit('sale', row.id)"
                >{{ cell(row, column.key) }}</Button
              >
              <template v-else>{{ cell(row, column.key) }}</template>
            </td>
          </tr>
          <tr v-if="!report.rows.length">
            <td :colspan="columns.length" class="!py-14 text-center">
              <ReceiptText :size="30" class="mx-auto mb-3 text-slate-300" />
              <p class="font-semibold text-slate-700">
                {{ emptyTitle || t("saleSummary.empty") }}
              </p>
              <p class="text-sm text-slate-500">
                {{ t("saleSummary.emptyHelp") }}
              </p>
            </td>
          </tr>
        </tbody>
        <tfoot v-if="report.rows.length && totals.length">
          <tr v-for="row in totals" :key="row.id">
            <td
              v-for="column in columns"
              :key="column.key"
              :data-label="columnLabel(column.key)"
              :class="{
                numeric: ['number', 'money', 'percent'].includes(column.format),
                'net-cell': column.key === highlightColumn,
              }"
            >
              {{ cell(row, column.key) }}
            </td>
          </tr>
        </tfoot>
      </table>
    </div>
    <div
      class="flex flex-wrap items-center justify-between gap-3 border-t border-slate-200 px-5 py-4 text-xs text-slate-500"
    >
      <div class="flex items-center gap-2">
        <span>{{ t("saleSummary.pageSize") }}</span><Select
          v-model="pageSize"
          :aria-label="t('saleSummary.pageSize')"
          :options="
            [10, 25, 50, 100].map((value) => ({
              value,
              label: String(value),
            }))
          "
          size="sm"
          variant="outline"
        />
      </div>
      <div class="flex items-center gap-3">
        <span>{{
          t("saleSummary.page", {
            page: report.pagination.page,
            pages: report.pagination.pages,
          })
        }}</span><Button
          variant="outline"
          icon="lucide-chevron-left"
          :aria-label="t('saleSummary.previous')"
          :disabled="loading || report.pagination.page <= 1"
          @click="$emit('page', report.pagination.page - 1)"
        /><Button
          variant="outline"
          icon="lucide-chevron-right"
          :aria-label="t('saleSummary.next')"
          :disabled="
            loading || report.pagination.page >= report.pagination.pages
          "
          @click="$emit('page', report.pagination.page + 1)"
        />
      </div>
    </div>
  </section>
</template>
<script setup lang="ts" generic="Row extends { id: string }">
import type { SaleReportColumn } from "../../../../../../../shared/saleReports";

import { Button, Select } from "frappe-ui";
import { ArrowDown, ArrowDownUp, Layers3, ReceiptText } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
withDefaults(
  defineProps<{
    report: {
      rows: Row[];
      pagination: { total: number; page: number; pages: number };
      sort: { by: string; direction: "asc" | "desc" };
    };
    totals: Row[];
    columns: SaleReportColumn[];
    title: string;
    help?: string;
    reportTitle: string;
    loading: boolean;
    expanded?: boolean;
    billLinks?: boolean;
    emptyTitle?: string;
    expandId?: string;
    highlightColumn?: string;
    rowCountLabel?: string;
    hideDimension?: boolean;
    compact?: boolean;
    sortOptions: { value: string; label: string }[];
    columnLabel: (key: string) => string;
    cell: (row: Row, key: string) => string;
  }>(),
  {
    expandId: "sale-summary-expand-trigger",
    highlightColumn: "total_minor",
  },
);
const sortBy = defineModel<string>("sortBy", { required: true });
const sortDir = defineModel<"asc" | "desc">("sortDir", { required: true });
const pageSize = defineModel<number>("pageSize", { required: true });
defineEmits<{
  expand: [];
  sort: [key: string];
  page: [page: number];
  sale: [id: string];
}>();
const { t } = useI18n();
</script>
<style scoped>
.report-table {
  width: 100%;
  border-collapse: separate;
  border-spacing: 0;
  white-space: nowrap;
  font-size: 13px;
}
.report-table th {
  position: sticky;
  top: 0;
  z-index: 1;
  background: #f8fafc;
  padding: 14px 20px;
  border-bottom: 1px solid #e2e8f0;
  color: #64748b;
  text-align: left;
  font-size: 11px;
  font-weight: 600;
}
.report-table td {
  padding: 17px 20px;
  border-bottom: 1px solid #f1f5f9;
  color: #475569;
}
.report-table td:first-child {
  white-space: normal;
  min-width: 170px;
  max-width: 340px;
}
.report-table-compact th,
.report-table-compact td {
  padding: 10px 12px;
}
.report-table .numeric {
  text-align: right;
  font-variant-numeric: tabular-nums;
}
.report-table .net-cell {
  color: #0f766e;
  font-weight: 600;
  background: #f0fdfa66;
}
.report-table tbody tr:hover td {
  background-color: #f8fafc;
}
.report-table tfoot {
  position: sticky;
  bottom: 0;
}
.report-table tfoot td {
  background: #f8fafc;
  border-top: 1px solid #e2e8f0;
  font-weight: 600;
}
</style>
