<template>
  <ModalPanel
    :open="true"
    :title="title"
    :close-on-backdrop="!saving"
    @close="!saving && emit('close')"
  >
    <Alert v-if="error" theme="red" :title="error" class="mb-3" role="alert" />
    <LoadingText v-if="loading" :text="t('common.loading')" />
    <template v-if="detail">
      <Alert
        v-if="salesChanged"
        theme="amber"
        :title="
          t(
            sales.length
              ? 'payroll.commissionSalesChanged'
              : 'payroll.noMatchingCommissionSales',
          )
        "
        class="mb-3"
      />
      <dl
        class="m-0 flex items-center justify-between gap-2 rounded-lg bg-surface-gray-1 px-3 py-2"
      >
        <dt class="text-sm font-medium">{{ t("payroll.commissionTotal") }}</dt>
        <dd class="m-0 font-semibold tabular-nums">
          {{
            formatPosAmount(
              detail.payslip.componentAmounts[code] ?? 0,
              detail.payslip.currency,
            )
          }}
        </dd>
      </dl>
      <ul
        v-if="sales.length"
        class="m-0 mt-2 list-none divide-y divide-outline-gray-1 p-0"
      >
        <PayrollPayslipLine
          v-for="line in sales"
          :key="line.id"
          :line="line"
          :label="componentLabel(line)"
          :currency="detail.payslip.currency"
          show-sale-as-label
        />
      </ul>
      <p v-else-if="!salesChanged" class="mb-0 mt-3 text-sm text-ink-gray-6">
        {{ t("payroll.noMatchingCommissionSales") }}
      </p>
    </template>
    <template #footer>
      <Button
        :label="t('common.close')"
        :disabled="saving"
        @click="emit('close')"
      />
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Button, LoadingText } from "frappe-ui";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import type { PayrollPayslipDetail } from "../../../../../../shared/employeePayroll";
import ModalPanel from "../../../components/ModalPanel.vue";
import { formatPosAmount } from "../../../utils/currency";
import { usePayrollComponentLabel } from "../composables/useEmployeePayroll";
import PayrollPayslipLine from "./PayrollPayslipLine.vue";

const props = defineProps<{
  code: string;
  detail?: PayrollPayslipDetail;
  loading?: boolean;
  saving?: boolean;
  error?: string;
}>();
const emit = defineEmits<{ close: [] }>();
const { t } = useI18n();
const componentLabel = usePayrollComponentLabel();
const title = computed(() => {
  const total = props.detail?.lines.find((line) => line.code === props.code);
  return total ? componentLabel(total) : t(`payroll.codes.${props.code}`);
});
const sales = computed(
  () =>
    props.detail?.commissionDetails.filter(
      (line) => line.code === props.code,
    ) ?? [],
);
const salesChanged = computed(() =>
  props.detail?.changedCommissionCodes.includes(props.code),
);
</script>
