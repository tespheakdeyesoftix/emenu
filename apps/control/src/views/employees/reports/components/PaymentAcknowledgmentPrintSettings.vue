<template>
  <ModalPanel
    :open="true"
    :title="t('payroll.printSettings')"
    @close="$emit('close')"
  >
    <form :id="formId" class="space-y-4" @submit.prevent="submit">
      <div class="grid gap-3 sm:grid-cols-2">
        <Select
          v-model="draft.layout"
          :label="t('payroll.payslipReport.layout')"
          :options="layouts"
          variant="outline"
          size="lg"
          align="start"
        />
        <PayrollPrintEmployeeSelect
          v-model="draft.payslipIds"
          :employees="employees"
        />
      </div>
      <div class="flex flex-wrap gap-x-5 gap-y-2">
        <Checkbox
          v-model="draft.showBranch"
          :label="t('payroll.payslipReport.showBranch')"
        />
        <Checkbox
          v-model="draft.compact"
          :label="t('payroll.acknowledgmentReport.compact')"
        />
      </div>
    </form>
    <template #footer>
      <div class="grid w-full grid-cols-2 gap-2 sm:flex sm:justify-end">
        <Button size="lg" :label="t('common.cancel')" @click="$emit('close')" />
        <Button
          type="submit"
          :form="formId"
          variant="solid"
          size="lg"
          :label="t('common.save')"
        />
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Button, Checkbox, Select } from "frappe-ui";
import { computed, reactive, useId } from "vue";
import { useI18n } from "vue-i18n";
import ModalPanel from "../../../../components/ModalPanel.vue";
import {
  paymentAcknowledgmentLayouts,
  type PaymentAcknowledgmentPrintSettings,
} from "../../composables/usePaymentAcknowledgmentPrintSettings";
import PayrollPrintEmployeeSelect from "./PayrollPrintEmployeeSelect.vue";

const props = defineProps<{
  settings: PaymentAcknowledgmentPrintSettings;
  employees: { label: string; value: string }[];
}>();
const emit = defineEmits<{
  save: [PaymentAcknowledgmentPrintSettings];
  close: [];
}>();
const formId = useId();
const availableIds = new Set(props.employees.map(({ value }) => value));
const draft = reactive({
  ...props.settings,
  payslipIds: props.settings.payslipIds.filter((id) => availableIds.has(id)),
});
const { t } = useI18n();
const layouts = computed(() =>
  paymentAcknowledgmentLayouts.map((value) => ({
    value,
    label: t(`payroll.acknowledgmentReport.layouts.${value}`),
  })),
);

function submit() {
  emit("save", { ...draft });
  emit("close");
}
</script>
