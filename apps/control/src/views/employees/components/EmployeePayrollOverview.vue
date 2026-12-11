<template>
  <section
    class="card min-w-0 rounded-2xl p-4 sm:p-6"
    aria-labelledby="payroll-estimate-title"
    :aria-busy="loading"
  >
    <div class="flex flex-wrap items-start justify-between gap-3">
      <div class="flex min-w-0 items-center gap-3">
        <span
          class="grid size-10 shrink-0 place-items-center rounded-xl bg-teal-50 text-teal-800"
        >
          <Banknote :size="20" aria-hidden="true" />
        </span>
        <div class="min-w-0">
          <h2
            id="payroll-estimate-title"
            class="m-0 text-base font-semibold text-ink-gray-9"
          >
            {{ t("payroll.overview.estimate") }}
          </h2>
          <p v-if="data" class="mb-0 mt-1 text-xs tabular-nums text-ink-gray-6">
            {{ payrollPeriod(data) }}
          </p>
        </div>
      </div>
      <Select
        v-if="currencyOptions.length > 1"
        v-model="currency"
        :options="currencyOptions"
        :aria-label="t('sales.columns.currency')"
        variant="outline"
        class="w-24"
      />
    </div>

    <Alert
      v-if="error"
      class="mt-4"
      theme="red"
      :title="error"
      :primary-action="{
        label: t('common.tryAgain'),
        onClick: () => emit('retry'),
      }"
    />
    <LoadingText
      v-else-if="loading && !estimate"
      class="mt-4"
      :text="t('common.loading')"
    />
    <template v-else-if="estimate">
      <p class="mb-4 mt-5 text-3xl font-semibold tabular-nums text-ink-gray-9">
        {{ money(netMinor) }}
      </p>
      <dl class="m-0 grid gap-3">
        <div
          v-for="item in components"
          :key="item.field"
          :class="{ 'text-red-700': item.field === 'advanceMinor' }"
        >
          <div
            class="flex flex-wrap items-baseline justify-between gap-x-3 text-sm"
          >
            <dt>{{ t(item.label) }}</dt>
            <dd class="m-0 font-medium tabular-nums">
              {{
                money(
                  item.field === "advanceMinor" && estimate.advanceMinor
                    ? -estimate.advanceMinor
                    : estimate[item.field],
                )
              }}
            </dd>
          </div>
          <div
            aria-hidden="true"
            class="mt-1.5 h-1.5 overflow-hidden rounded-full bg-surface-gray-2"
          >
            <div
              class="h-full rounded-full"
              :class="item.color"
              :style="{ width: share(estimate[item.field]) }"
            />
          </div>
        </div>
      </dl>

      <div class="mt-6 border-t border-outline-gray-1 pt-5">
        <div class="h-64 sm:h-72">
          <BarChart
            :title="t('payroll.overview.trend')"
            :data="trend"
            x="label"
            :y="['finalized', 'estimated']"
            :y-axis="{ format: axisMoney }"
            :series-config="{
              finalized: {
                label: t('payroll.overview.finalizedNet'),
                color: '#3b82f6',
                format: money,
              },
              estimated: {
                label: t('payroll.overview.estimate'),
                color: '#0d9488',
                format: money,
              },
            }"
            stacked
          />
        </div>
      </div>
    </template>
  </section>
</template>

<script setup lang="ts">
import { Alert, LoadingText, Select } from "frappe-ui";
import { Banknote } from "lucide-vue-next";
import { computed, defineAsyncComponent, ref } from "vue";
import { useI18n } from "vue-i18n";
import type {
  PayrollCurrency,
  PayrollOverview,
} from "../../../../../../shared/employeePayroll";
import { formatPosAmount } from "../../../utils/currency";
import { payrollPeriod } from "../payrollPresentation";

const BarChart = defineAsyncComponent(() =>
  import("frappe-ui/charts").then((module) => module.BarChart),
);
const props = defineProps<{
  data?: PayrollOverview;
  loading: boolean;
  error: string;
}>();
const emit = defineEmits<{ retry: [] }>();
const { locale, t } = useI18n();
const preferredCurrency = ref<PayrollCurrency>();
const estimate = computed(
  () =>
    props.data?.currencies.find(
      (row) => row.currency === preferredCurrency.value,
    ) ?? props.data?.currencies[0],
);
const currency = computed({
  get: () => estimate.value?.currency ?? "USD",
  set: (value: PayrollCurrency) => {
    preferredCurrency.value = value;
  },
});
const currencyOptions = computed(
  () =>
    props.data?.currencies.map(({ currency }) => ({
      label: currency,
      value: currency,
    })) ?? [],
);
const components = [
  {
    field: "basicMinor",
    label: "payroll.codes.BASIC_SALARY",
    color: "bg-slate-500",
  },
  {
    field: "standardMinor",
    label: "payroll.codes.STANDARD_COMMISSION",
    color: "bg-emerald-600",
  },
  {
    field: "otMinor",
    label: "payroll.codes.OT_COMMISSION",
    color: "bg-sky-600",
  },
  {
    field: "advanceMinor",
    label: "payroll.overview.advanceDeduction",
    color: "bg-red-500",
  },
] as const;
const grossMinor = computed(() => {
  const row = estimate.value;
  return row ? row.basicMinor + row.standardMinor + row.otMinor : 0;
});
const netMinor = computed(
  () => grossMinor.value - (estimate.value?.advanceMinor ?? 0),
);
const share = (amount: number) =>
  `${Math.max(0, Math.min(100, (amount / Math.max(1, grossMinor.value)) * 100))}%`;
const money = (amount: number) => formatPosAmount(amount, currency.value);
const axisMoney = (amount: number) =>
  new Intl.NumberFormat(locale.value, {
    style: "currency",
    currency: currency.value,
    notation: "compact",
  }).format(currency.value === "USD" ? amount / 100 : amount);
const trend = computed(() => {
  const formatter = new Intl.DateTimeFormat(locale.value, {
    month: "short",
    timeZone: "UTC",
  });
  return (
    estimate.value?.trend.map(({ month, netMinor }) => ({
      label: formatter.format(new Date(`${month}T00:00:00Z`)),
      finalized: month === props.data?.periodStart ? null : netMinor,
      estimated: month === props.data?.periodStart ? netMinor : null,
    })) ?? []
  );
});
</script>
