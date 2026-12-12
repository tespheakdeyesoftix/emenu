<template>
  <ModalPanel
    :open="true"
    :title="t('payroll.cancelPayment')"
    :close-on-backdrop="!saving && !submitting"
    @close="close"
  >
    <form :id="formId" class="space-y-4" @submit.prevent="submit">
      <p class="text-sm text-ink-gray-6">
        {{ t("payroll.cancelPaymentHelp") }}
      </p>
      <ul
        class="m-0 max-h-48 list-none divide-y divide-outline-gray-1 overflow-y-auto p-0"
      >
        <li
          v-for="payslip in payslips"
          :key="payslip.id"
          class="flex justify-between gap-3 py-2 text-sm"
        >
          <span>{{ payslip.employeeName }}</span>
          <span class="whitespace-nowrap font-medium">{{
            formatPosAmount(payslip.netMinor, payslip.currency)
          }}</span>
        </li>
      </ul>
      <Textarea
        v-model="note"
        :label="t('payroll.reason')"
        :disabled="saving || submitting"
        required
        :maxlength="1000"
      />
      <Alert v-if="error" theme="red" :title="error" role="alert" />
    </form>
    <template #footer>
      <div class="grid w-full gap-2 sm:flex sm:justify-end">
        <Button
          size="lg"
          :label="t('common.close')"
          :disabled="saving || submitting"
          @click="close"
        />
        <Button
          theme="red"
          variant="solid"
          type="submit"
          :form="formId"
          :label="t('payroll.cancelPayment')"
          size="lg"
          :disabled="!canCancel"
          :loading="saving || submitting"
        />
      </div>
    </template>
  </ModalPanel>
</template>
<script setup lang="ts">
import { Alert, Button, Textarea } from "frappe-ui";
import { useId } from "vue";
import { useI18n } from "vue-i18n";
import ModalPanel from "../../../components/ModalPanel.vue";
import { formatPosAmount } from "../../../utils/currency";
import {
  usePayrollPaymentCancellationForm,
  type PayrollCancellationDialogProps,
} from "../composables/usePayrollPaymentCancellationForm";
const props = defineProps<PayrollCancellationDialogProps>();
const emit = defineEmits<{ close: [] }>();
const { t } = useI18n();
const formId = useId();
const { note, submitting, canCancel, submit } =
  usePayrollPaymentCancellationForm(props, () => emit("close"));
function close() {
  if (!props.saving && !submitting.value) emit("close");
}
</script>
