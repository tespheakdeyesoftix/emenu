<template>
  <ModalPanel
    :open="true"
    :title="t('payroll.recordPayment')"
    :close-on-backdrop="!saving"
    @close="close"
  >
    <form :id="formId" class="space-y-4" @submit.prevent="submit">
      <Alert v-if="error" theme="red" :title="error" role="alert" />
      <p class="m-0 text-sm text-ink-gray-7">{{ t("payroll.paymentHelp") }}</p>
      <dl
        v-if="payslips"
        class="m-0 flex flex-wrap items-center justify-between gap-2 rounded-lg bg-surface-gray-1 p-3 text-sm"
      >
        <dt>
          {{ t("payroll.selectedForPayment", { count: payslips.length }) }}
        </dt>
        <dd
          v-for="total in totals"
          :key="total.currency"
          class="m-0 font-semibold tabular-nums"
        >
          {{ formatPosAmount(total.netMinor, total.currency) }}
        </dd>
      </dl>
      <div class="grid gap-3 sm:grid-cols-2">
        <DateFilter
          v-model="paidOn"
          :label="t('payroll.paymentDate')"
          :disabled="saving"
        />
        <Select
          v-model="method"
          :options="methodOptions"
          :label="t('payroll.paymentMethod')"
          variant="outline"
          size="lg"
          side="bottom"
          align="start"
          :disabled="saving"
        />
      </div>
      <TextInput
        v-model="reference"
        :label="t('payroll.paymentReference')"
        maxlength="200"
        variant="outline"
        size="lg"
        :disabled="saving"
      />
    </form>
    <template #footer>
      <div class="grid w-full grid-cols-2 gap-2 sm:flex sm:justify-end">
        <Button
          :label="t('common.cancel')"
          size="lg"
          :disabled="saving"
          @click="close"
        />
        <Button
          type="submit"
          :form="formId"
          variant="solid"
          size="lg"
          :label="t('payroll.recordPayment')"
          :disabled="!canRecord"
          :loading="saving"
        />
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Button, Select, TextInput } from "frappe-ui";
import { computed, ref, useId } from "vue";
import { useI18n } from "vue-i18n";
import type {
  PayrollPaymentInput,
  PayrollPayslip,
} from "../../../../../../shared/employeePayroll";
import DateFilter from "../../../components/DateFilter.vue";
import ModalPanel from "../../../components/ModalPanel.vue";
import { formatPosAmount } from "../../../utils/currency";
import { payrollTotalsByCurrency } from "../composables/useEmployeePayroll";

const props = defineProps<{
  today: string;
  saving: boolean;
  error: string;
  payslips?: PayrollPayslip[];
  save: (input: PayrollPaymentInput) => Promise<boolean>;
}>();
const emit = defineEmits<{ close: [] }>();
const { t } = useI18n();
const formId = useId();
const paidOn = ref(props.today);
const method = ref("bank_transfer");
const reference = ref("");
const totals = computed(() => payrollTotalsByCurrency(props.payslips ?? []));
const canRecord = computed(() =>
  Boolean(
    paidOn.value &&
    method.value &&
    !props.saving &&
    props.payslips?.length !== 0,
  ),
);
const methodOptions = computed(() =>
  ["bank_transfer", "cash", "other"].map((value) => ({
    value,
    label: t(`payroll.methods.${value}`),
  })),
);

function close() {
  if (!props.saving) emit("close");
}

async function submit() {
  if (!canRecord.value) return;
  if (
    await props.save({
      paidOn: paidOn.value,
      method: method.value,
      reference: reference.value.trim(),
    })
  )
    emit("close");
}
</script>
