<template>
  <ModalPanel
    :open="true"
    :title="t('advance.repaySalaryAdvance')"
    :close-on-backdrop="!saving"
    @close="close"
  >
    <form
      id="payroll-advance-repayment"
      class="space-y-3"
      @submit.prevent="submit"
    >
      <Alert v-if="error" theme="red" :title="error" role="alert" />
      <Select
        v-model="advanceId"
        :options="advanceOptions"
        :label="t('advance.selectAdvance')"
        :disabled="saving"
      />
      <template v-if="selected">
        <dl class="m-0 space-y-1 rounded-lg bg-surface-gray-1 p-3 text-sm">
          <div class="flex items-center justify-between gap-2">
            <dt>{{ t("advance.balance") }}</dt>
            <dd class="m-0 font-semibold tabular-nums">
              {{ formatPosAmount(selected.remainingMinor, currency) }}
            </dd>
          </div>
          <div
            v-if="selected.scheduledMinor"
            class="flex items-center justify-between gap-2"
          >
            <dt>{{ t("advance.available") }}</dt>
            <dd class="m-0 font-semibold tabular-nums">
              {{ formatPosAmount(availableMinor, currency) }}
            </dd>
          </div>
        </dl>
        <p
          v-if="selected.reason"
          class="m-0 break-words text-xs text-ink-gray-6"
        >
          {{ selected.reason }}
        </p>
        <TextInput
          v-model="amount"
          type="number"
          inputmode="decimal"
          :label="t('payroll.amount', { currency })"
          :min="1 / factor"
          :step="1 / factor"
          :max="maximumMinor / factor"
          :disabled="saving"
          required
        />
        <p
          v-if="maximumMinor < availableMinor"
          class="m-0 text-xs text-ink-gray-6"
        >
          {{
            t("advance.payslipLimit", {
              amount: formatPosAmount(maximumMinor, currency),
            })
          }}
        </p>
      </template>
    </form>
    <template #footer>
      <Button
        type="button"
        :label="t('common.cancel')"
        :disabled="saving"
        @click="close"
      />
      <Button
        type="submit"
        form="payroll-advance-repayment"
        variant="solid"
        :label="t('advance.schedule')"
        :disabled="!canSave"
        :loading="saving"
      />
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Button, Select, TextInput } from "frappe-ui";
import { computed, ref } from "vue";
import { useI18n } from "vue-i18n";
import {
  bookingMoneyFactor,
  hasPrecision,
} from "../../../../../../shared/bookingQuote";
import type {
  PayrollDraftAction,
  PayrollPayslipDetail,
} from "../../../../../../shared/employeePayroll";
import ModalPanel from "../../../components/ModalPanel.vue";
import { formatPosAmount } from "../../../utils/currency";
import { attendanceDate } from "../composables/useAttendance";

const props = defineProps<{
  detail: PayrollPayslipDetail;
  saving: boolean;
  error: string;
  save: (
    input: Extract<PayrollDraftAction, { action: "advance-repayment" }>,
  ) => Promise<boolean>;
}>();
const emit = defineEmits<{ close: [] }>();
const { t } = useI18n();
const advanceId = ref(
  props.detail.outstandingAdvances.length === 1
    ? props.detail.outstandingAdvances[0].id
    : "",
);
const amount = ref("");
const currency = computed(() => props.detail.payslip.currency);
const factor = computed(() => bookingMoneyFactor(currency.value));
const selected = computed(() =>
  props.detail.outstandingAdvances.find(({ id }) => id === advanceId.value),
);
const availableMinor = computed(() =>
  selected.value
    ? selected.value.remainingMinor - selected.value.scheduledMinor
    : 0,
);
const maximumMinor = computed(() =>
  Math.max(0, Math.min(availableMinor.value, props.detail.payslip.netMinor)),
);
const amountMinor = computed(() =>
  Math.round(Number(amount.value) * factor.value),
);
const canSave = computed(() =>
  Boolean(
    selected.value &&
    hasPrecision(Number(amount.value), factor.value) &&
    amountMinor.value > 0 &&
    amountMinor.value <= maximumMinor.value,
  ),
);
const advanceOptions = computed(() => [
  { label: t("advance.selectAdvance"), value: "" },
  ...props.detail.outstandingAdvances.map((advance) => ({
    label: `${attendanceDate(advance.advancedOn)} · ${advance.branchName} · ${formatPosAmount(advance.remainingMinor, currency.value)}`,
    value: advance.id,
  })),
]);
function close() {
  if (!props.saving) emit("close");
}
async function submit() {
  if (!selected.value || !canSave.value || props.saving) return;
  if (
    await props.save({
      action: "advance-repayment",
      advanceId: selected.value.id,
      advanceRevision: selected.value.revision,
      amountMinor: amountMinor.value,
    })
  )
    emit("close");
}
</script>
