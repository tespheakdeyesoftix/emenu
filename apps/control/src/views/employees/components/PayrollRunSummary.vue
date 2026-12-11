<template>
  <section class="mb-4" aria-labelledby="payroll-totals">
    <h2 id="payroll-totals" class="mb-2 mt-0 text-base font-semibold">
      {{ t("payroll.runTotals") }}
    </h2>
    <dl
      class="m-0 grid grid-cols-2 gap-2 sm:grid-cols-3 lg:grid-cols-4 2xl:grid-cols-7"
    >
      <div
        v-for="component in components"
        :key="component.code"
        class="min-w-0 rounded-xl border border-outline-gray-1 bg-surface-white px-3 py-2.5"
        :class="{ 'text-red-700': component.direction === 'deduction' }"
      >
        <dt class="break-words text-xs font-medium">
          {{ componentLabel(component) }}
        </dt>
        <dd
          v-for="total in totals"
          :key="total.currency"
          class="m-0 mt-1 break-words text-lg font-semibold tabular-nums"
        >
          {{
            formatPosAmount(
              total.componentAmounts.get(component.code) ?? 0,
              total.currency,
            )
          }}
        </dd>
      </div>
      <div
        class="min-w-0 rounded-xl border border-teal-100 bg-teal-50/60 px-3 py-2.5 text-teal-900"
      >
        <dt class="text-xs font-medium">{{ t("payroll.net") }}</dt>
        <dd
          v-for="total in totals"
          :key="total.currency"
          class="m-0 mt-1 break-words text-lg font-semibold tabular-nums"
        >
          {{ formatPosAmount(total.netMinor, total.currency) }}
        </dd>
      </div>
    </dl>
  </section>
</template>

<script setup lang="ts">
import { useI18n } from "vue-i18n";
import type { PayrollComponent } from "../../../../../../shared/employeePayroll";
import { formatPosAmount } from "../../../utils/currency";
import {
  usePayrollComponentLabel,
  type PayrollCurrencyTotals,
} from "../composables/useEmployeePayroll";

defineProps<{
  components: PayrollComponent[];
  totals: PayrollCurrencyTotals[];
}>();
const { t } = useI18n();
const componentLabel = usePayrollComponentLabel();
</script>
