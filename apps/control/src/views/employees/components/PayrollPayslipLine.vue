<template>
  <li class="flex flex-wrap items-start gap-2 py-2">
    <div class="min-w-0 flex-1 basis-32">
      <p class="m-0 break-words font-medium" :class="deductionColor">
        <slot name="label" :label="rowLabel">{{ rowLabel }}</slot>
      </p>
      <p
        v-if="showsReason && !editable && line.reason"
        class="mb-0 mt-0.5 break-words text-sm text-ink-gray-6"
      >
        {{ line.reason }}
      </p>
      <p
        v-if="saleDetails"
        class="mb-0 mt-0.5 break-words text-xs text-ink-gray-6"
      >
        {{ saleDetails }}
      </p>
      <dl
        v-if="showSaleAsLabel && (line.postingDate || line.room)"
        class="m-0 mt-1 flex flex-wrap gap-x-4 gap-y-1 text-xs"
      >
        <div v-if="line.postingDate" class="flex flex-wrap gap-x-1.5">
          <dt class="text-ink-gray-6">{{ t("pages.orders.postingDate") }}</dt>
          <dd class="m-0 tabular-nums">
            <time :datetime="line.postingDate">{{
              formatBusinessDate(line.postingDate)
            }}</time>
          </dd>
        </div>
        <div v-if="line.room" class="flex min-w-0 flex-wrap gap-x-1.5">
          <dt class="text-ink-gray-6">{{ t("payroll.room") }}</dt>
          <dd class="m-0 min-w-0 break-words">{{ line.room }}</dd>
        </div>
      </dl>
      <p
        v-if="
          line.originalCurrency &&
          line.originalMinor !== null &&
          line.originalCurrency !== currency
        "
        class="mb-0 mt-0.5 break-words text-xs text-ink-gray-6"
      >
        {{
          t("payroll.originalAmount", {
            amount: formatPosAmount(line.originalMinor, line.originalCurrency),
            rate: line.exchangeRate,
          })
        }}
      </p>
    </div>
    <p
      class="m-0 shrink-0 text-sm font-semibold tabular-nums"
      :class="deductionColor"
    >
      {{ sign }}{{ formatPosAmount(line.amountMinor, currency) }}
    </p>
    <TextInput
      v-if="showsReason && editable"
      class="order-last w-full sm:order-none sm:w-56"
      variant="outline"
      size="sm"
      maxlength="500"
      :model-value="reason ?? ''"
      :placeholder="t('payroll.reason')"
      :aria-label="t('payroll.editReasonFor', { name: rowLabel })"
      :disabled="reasonDisabled"
      @update:model-value="emit('reason', String($event ?? ''))"
    />
    <Button
      v-if="
        editable &&
        line.code !== 'BASIC_SALARY' &&
        !isPayrollCommission(line.code) &&
        (line.source === 'manual' || line.source === 'refund_review')
      "
      variant="ghost"
      icon="lucide-trash-2"
      :aria-label="t('payroll.removeLine', { name: label })"
      :disabled="removeDisabled"
      @click="emit('remove')"
    />
  </li>
</template>

<script setup lang="ts">
import { Button, TextInput } from "frappe-ui";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import {
  isPayrollCommission,
  type PayrollCurrency,
  type PayrollLine,
} from "../../../../../../shared/employeePayroll";
import { formatPosAmount } from "../../../utils/currency";
import { saleUuidSuffix } from "../../../utils/saleReference";
import { formatBusinessDate } from "../../../utils/salesTable";
import { payrollCommissionSaleDescription } from "../payrollPresentation";

const props = defineProps<{
  line: PayrollLine;
  label: string;
  currency: PayrollCurrency;
  reason?: string;
  editable?: boolean;
  reasonDisabled?: boolean;
  removeDisabled?: boolean;
  showSaleAsLabel?: boolean;
}>();
const emit = defineEmits<{ reason: [value: string]; remove: [] }>();
const { t } = useI18n();
const showsReason = computed(() => !isPayrollCommission(props.line.code));
const saleReference = computed(
  () =>
    props.line.saleDocumentNumber?.trim() ||
    (props.line.saleId
      ? t("payroll.saleReference", { id: saleUuidSuffix(props.line.saleId) })
      : ""),
);
const rowLabel = computed(
  () => (props.showSaleAsLabel && saleReference.value) || props.label,
);
const saleDetails = computed(() =>
  props.showSaleAsLabel
    ? payrollCommissionSaleDescription(props.line, (minutes) =>
        t("portions.durationShort", { minutes }),
      )
    : saleReference.value &&
      [saleReference.value, props.line.earningBranchName]
        .filter(Boolean)
        .join(" · "),
);
const deductionColor = computed(() =>
  props.line.direction === "deduction" ? "text-red-700" : "",
);
const sign = computed(() => {
  const { amountMinor, direction, isReduction } = props.line;
  if (!amountMinor) return "";
  if (direction === "deduction") return isReduction ? "+" : "−";
  return isReduction ? "−" : "";
});
</script>
