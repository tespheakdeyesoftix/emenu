<template>
  <section class="card p-4 sm:p-5" :aria-label="t('payroll.filters')">
    <div
      class="grid items-center gap-2.5 min-[360px]:grid-cols-2 lg:flex lg:flex-wrap"
    >
      <Select
        v-for="field in filterFields"
        :key="field.key"
        :model-value="filters[field.key]"
        :options="field.options"
        :aria-label="field.label"
        size="lg"
        variant="outline"
        class="w-full min-w-0 lg:w-48"
        @update:model-value="
          emit('update:filters', {
            ...filters,
            [field.key]: String($event ?? ''),
          })
        "
      />
      <Button
        variant="ghost"
        size="lg"
        class="justify-self-start lg:ms-auto"
        icon-left="lucide-rotate-ccw"
        :label="t('pages.orders.clearFilters')"
        :disabled="!hasFilters"
        @click="emit('update:filters', { month: '', branchId: '', status: '' })"
      />
    </div>
  </section>
  <section class="card mt-5 overflow-hidden" :aria-busy="loading">
    <LoadingText
      v-if="loading"
      :text="t('common.loading')"
      role="status"
      class="sr-only"
    />
    <div v-if="error" class="p-5">
      <Alert theme="red" :title="error" />
      <Button variant="subtle" class="mt-3" @click="emit('load', page)">
        {{ t("common.tryAgain") }}
      </Button>
    </div>
    <div
      v-else-if="loading && !runs.length"
      class="space-y-4 p-5"
      aria-hidden="true"
    >
      <div
        v-for="row in 6"
        :key="row"
        class="h-12 animate-pulse rounded-lg bg-surface-gray-2"
      />
    </div>
    <div
      v-else-if="!runs.length"
      class="flex flex-col items-center px-6 py-16 text-center"
    >
      <div class="mb-4 rounded-2xl bg-surface-gray-2 p-4 text-ink-gray-5">
        <Banknote :size="26" aria-hidden="true" />
      </div>
      <h2 class="m-0 text-lg font-semibold text-ink-gray-9">
        {{ t(hasFilters ? "payroll.noMatchingRuns" : "payroll.noRuns") }}
      </h2>
    </div>
    <div v-else class="overflow-x-auto" :class="{ 'opacity-60': loading }">
      <ResponsiveListView
        card-action
        :columns="columns"
        :rows="runs"
        row-key="id"
        :options="options"
        class="!w-full !min-w-[47rem] p-2 [&_a:focus-visible]:outline [&_a:focus-visible]:outline-2 [&_a:focus-visible]:-outline-offset-2 [&_a:focus-visible]:outline-outline-gray-4"
      >
        <template #cell="{ column, row }">
          <div
            v-if="column.key === 'periodStart'"
            class="font-medium tabular-nums"
          >
            {{ payrollPeriod(row) }}
            <div class="text-xs font-normal text-ink-gray-6">
              {{ payrollRunReference(row.id) }}
            </div>
          </div>
          <span
            v-else-if="column.key === 'branchName'"
            class="block truncate"
            :title="row.branchName ?? undefined"
          >
            {{ row.branchName ?? t("payroll.allBranches") }}
          </span>
          <Badge
            v-else-if="column.key === 'status'"
            :theme="payrollStatusTheme(row)"
            :label="t(payrollStatusLabels[row.status])"
          />
          <span v-else-if="column.key === 'employees'" class="tabular-nums">{{
            n(row.employees)
          }}</span>
          <Badge
            v-else-if="row.pendingPayments"
            theme="amber"
            :label="n(row.pendingPayments)"
          />
          <span v-else class="tabular-nums text-ink-gray-6">{{
            row.finalizedAt ? n(0) : "—"
          }}</span>
        </template>
      </ResponsiveListView>
    </div>
    <div
      v-if="list?.total && !error"
      class="flex flex-wrap items-center justify-between gap-3 border-t border-outline-gray-1 px-5 py-4"
    >
      <span class="text-sm text-ink-gray-5" aria-live="polite">{{
        t("sales.showing", {
          from: runs.length ? (page - 1) * pageSize + 1 : 0,
          to: runs.length ? Math.min(page * pageSize, list.total) : 0,
          total: list.total,
        })
      }}</span>
      <div class="flex items-center gap-2">
        <Button
          variant="subtle"
          :disabled="loading || page === 1"
          @click="emit('load', page - 1)"
        >
          {{ t("pages.orders.previous") }}
        </Button>
        <span class="px-2 text-sm text-ink-gray-6">{{
          t("pages.orders.page", { page })
        }}</span>
        <Button
          variant="subtle"
          :disabled="loading || page * pageSize >= list.total"
          @click="emit('load', page + 1)"
        >
          {{ t("pages.orders.next") }}
        </Button>
      </div>
    </div>
  </section>
</template>

<script setup lang="ts">
import { Alert, Badge, Button, LoadingText, Select } from "frappe-ui";
import { Banknote } from "lucide-vue-next";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import {
  payrollRunStatuses,
  type PayrollRunFilters,
  type PayrollRunList,
} from "../../../../../../shared/employeePayroll";
import ResponsiveListView from "../../../components/ResponsiveListView.vue";
import {
  payrollPeriod,
  payrollRunReference,
  payrollStatusLabels,
  payrollStatusTheme,
} from "../payrollPresentation";

const props = defineProps<{
  list?: PayrollRunList;
  loading: boolean;
  error: string;
  page: number;
  pageSize: number;
  filters: PayrollRunFilters;
}>();
const emit = defineEmits<{
  load: [page: number];
  "update:filters": [filters: PayrollRunFilters];
}>();
const { locale, n, t } = useI18n();
const runs = computed(() => props.list?.runs ?? []);
const hasFilters = computed(() => Object.values(props.filters).some(Boolean));
const filterFields = computed(() => {
  const formatMonth = new Intl.DateTimeFormat(locale.value, {
    month: "long",
    year: "numeric",
    timeZone: "UTC",
  });
  const branches = props.list?.filterBranches ?? props.list?.branches ?? [];
  const fields: {
    key: keyof PayrollRunFilters;
    label: string;
    options: { value: string; label: string }[];
  }[] = [
    {
      key: "month",
      label: t("payroll.month"),
      options: [
        { value: "", label: t("payroll.allMonths") },
        ...(props.list?.months ?? []).map((month) => ({
          value: month,
          label: formatMonth.format(new Date(`${month}-01T00:00:00Z`)),
        })),
      ],
    },
  ];
  if (branches.length > 1)
    fields.push({
      key: "branchId",
      label: t("employee.branch"),
      options: [
        { value: "", label: t("payroll.allBranches") },
        ...branches.map(({ id, name }) => ({ value: id, label: name })),
      ],
    });
  fields.push({
    key: "status",
    label: t("employee.status"),
    options: [
      { value: "", label: t("pages.orders.allStatuses") },
      ...payrollRunStatuses.map((status) => ({
        value: status,
        label: t(payrollStatusLabels[status]),
      })),
    ],
  });
  return fields;
});
const columns = computed(() => [
  {
    key: "periodStart",
    label: t("payroll.payPeriod"),
    width: "minmax(13rem, 1fr)",
  },
  {
    key: "branchName",
    label: t("employee.branch"),
    width: "minmax(9rem, 1fr)",
  },
  { key: "employees", label: t("payroll.employees"), width: "6rem" },
  { key: "status", label: t("employee.status"), width: "9rem" },
  { key: "pendingPayments", label: t("payroll.paymentsDue"), width: "8rem" },
]);
const options = {
  selectable: false,
  rowHeight: 64,
  getRowRoute: (row: PayrollRunList["runs"][number]) => ({
    name: "employeePayroll",
    params: { payrollId: row.id },
  }),
};
</script>
