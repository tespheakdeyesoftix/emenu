<template>
  <div :aria-busy="loading">
    <Alert v-if="error" theme="red" :title="error" role="alert" />
    <div
      v-else-if="loading && !data"
      role="status"
      class="grid gap-3 md:grid-cols-3"
    >
      <span class="sr-only">{{ t("common.loading") }}</span>
      <div
        v-for="index in 3"
        :key="index"
        aria-hidden="true"
        class="h-36 animate-pulse rounded-xl bg-surface-gray-2"
      />
    </div>
    <div v-else-if="data" class="grid gap-3 md:grid-cols-3">
      <section
        v-for="period in periods"
        :key="period.key"
        class="flex min-w-0 flex-col rounded-xl border border-outline-gray-1 bg-surface-base p-3.5 sm:p-4"
      >
        <div class="flex items-start gap-2.5">
          <span
            class="grid size-8 shrink-0 place-items-center rounded-lg"
            :class="period.accent"
          >
            <component :is="period.icon" :size="16" aria-hidden="true" />
          </span>
          <div class="min-w-0">
            <h4 class="m-0 text-sm font-semibold text-ink-gray-9">
              {{ period.label }}
            </h4>
            <p class="m-0 mt-0.5 text-xs tabular-nums text-ink-gray-6">
              {{ period.subtitle }}
            </p>
          </div>
        </div>
        <p
          class="m-0 mt-auto break-words pt-3 text-2xl font-semibold tabular-nums text-ink-gray-9"
        >
          {{
            formatPosAmount(
              period.amount.standardMinor + period.amount.otMinor,
              data.currency,
            )
          }}
        </p>
        <dl
          class="m-0 mt-3 grid grid-cols-2 gap-3 border-t border-outline-gray-1 pt-2.5"
        >
          <div v-for="rate in rates" :key="rate.key" class="min-w-0">
            <dt class="flex items-center gap-1.5 text-xs text-ink-gray-6">
              <span
                class="size-1.5 shrink-0 rounded-full"
                :class="rate.color"
                aria-hidden="true"
              />
              {{ t(rate.label) }}
            </dt>
            <dd
              class="m-0 mt-1 break-words text-sm font-semibold tabular-nums text-ink-gray-8"
            >
              {{ formatPosAmount(period.amount[rate.key], data.currency) }}
            </dd>
          </div>
        </dl>
      </section>
    </div>
  </div>
</template>

<script setup lang="ts">
import { Alert } from "frappe-ui";
import { CalendarDays, CalendarRange, Wallet } from "lucide-vue-next";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import type { EmployeeCommissionKpis } from "../../../../../../shared/employeeCommissionSummary";
import { formatPosAmount } from "../../../utils/currency";
import { formatBusinessDate } from "../../../utils/salesTable";

const props = defineProps<{
  data?: EmployeeCommissionKpis;
  loading: boolean;
  error: string;
}>();
const { t } = useI18n();
const rates = [
  {
    key: "standardMinor",
    label: "employeeCommission.metrics.standard_minor",
    color: "bg-teal-500",
  },
  {
    key: "otMinor",
    label: "employeeCommission.metrics.overtime_minor",
    color: "bg-sky-500",
  },
] as const;
const periods = computed(() => {
  const { data } = props;
  if (!data) return [];
  const today = formatBusinessDate(data.date);
  return [
    {
      key: "today",
      label: t("employeeCommission.kpis.today"),
      subtitle: today,
      amount: data.today,
      icon: CalendarDays,
      accent: "bg-teal-50 text-teal-700 dark:bg-teal-950/40 dark:text-teal-300",
    },
    {
      key: "monthToDate",
      label: t("employeeCommission.kpis.monthToDate"),
      subtitle:
        data.monthStart === data.date
          ? today
          : `${formatBusinessDate(data.monthStart)} – ${today}`,
      amount: data.monthToDate,
      icon: CalendarRange,
      accent: "bg-sky-50 text-sky-700 dark:bg-sky-950/40 dark:text-sky-300",
    },
    {
      key: "unpaid",
      label: t("employeeCommission.kpis.unpaid"),
      subtitle: t("employeeCommission.kpis.allOutstanding"),
      amount: data.unpaid,
      icon: Wallet,
      accent:
        "bg-amber-50 text-amber-700 dark:bg-amber-950/40 dark:text-amber-300",
    },
  ];
});
</script>
