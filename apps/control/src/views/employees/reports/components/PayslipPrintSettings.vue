<template>
  <ModalPanel
    :open="true"
    :title="t('payroll.payslipReport.settings')"
    @close="$emit('close')"
  >
    <form :id="formId" class="space-y-4" @submit.prevent="submit">
      <div class="grid gap-3 sm:grid-cols-2">
        <Select
          v-model="draft.layout"
          :options="layouts"
          :label="t('payroll.payslipReport.layout')"
          variant="outline"
          size="lg"
          side="bottom"
          align="start"
        />
        <Select
          v-model="draft.perPage"
          :options="pageOptions"
          :label="t('payroll.payslipReport.perPage')"
          variant="outline"
          size="lg"
          side="bottom"
          align="start"
        />
        <PayrollPrintEmployeeSelect
          v-model="draft.payslipIds"
          :employees="employees"
        />
        <Select
          v-model="draft.totalsDisplay"
          :options="totalsOptions"
          :label="t('payroll.payslipReport.totalsDisplay')"
          variant="outline"
          size="lg"
          side="bottom"
          align="start"
        />
      </div>
      <div class="flex flex-wrap gap-x-5 gap-y-2">
        <Checkbox
          v-model="draft.cutLines"
          :label="t('payroll.payslipReport.cutLines')"
        />
        <Checkbox
          v-model="draft.showBranch"
          :label="t('payroll.payslipReport.showBranch')"
        />
        <Checkbox
          v-model="draft.componentColumns"
          :label="t('payroll.payslipReport.componentColumns')"
        />
        <Checkbox
          v-model="draft.hideZeroAmounts"
          :label="t('payroll.payslipReport.hideZeroAmounts')"
        />
      </div>
      <PayrollPrintComponentPicker
        v-model="draft.hiddenCodes"
        :components="components"
      />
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
  payslipLayouts,
  payslipsPerPageOptions,
  payslipTotalsDisplays,
  type PayslipPrintPreferences,
} from "../../composables/usePayslipPrintSettings";
import PayrollPrintEmployeeSelect from "./PayrollPrintEmployeeSelect.vue";
import PayrollPrintComponentPicker from "./PayrollPrintComponentPicker.vue";

const props = defineProps<{
  settings: PayslipPrintPreferences;
  employees: { label: string; value: string }[];
  components: { code: string; label: string }[];
}>();
const emit = defineEmits<{ save: [PayslipPrintPreferences]; close: [] }>();
const formId = useId();
const draft = reactive({ ...props.settings });
const { t, n } = useI18n();
const layouts = computed(() =>
  payslipLayouts.map((value) => ({
    value,
    label: t(`payroll.payslipReport.layouts.${value}`),
  })),
);
const pageOptions = computed(() =>
  payslipsPerPageOptions.map((value) => ({ value, label: n(value) })),
);
const totalsOptions = computed(() =>
  payslipTotalsDisplays.map((value) => ({
    value,
    label: t(`payroll.payslipReport.totalsDisplays.${value}`),
  })),
);

function submit() {
  emit("save", { ...draft });
  emit("close");
}
</script>
