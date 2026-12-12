<template>
  <ModalPanel
    :open="true"
    :title="t('payroll.printSettings')"
    @close="$emit('close')"
  >
    <form :id="formId" class="grid gap-3" @submit.prevent="submit">
      <Checkbox
        v-model="draft.showBranch"
        :label="t('payroll.payslipReport.showBranch')"
      />
      <PayrollPrintComponentPicker
        v-model="draft.hiddenCodes"
        :components="components"
      />
      <fieldset
        class="m-0 min-w-0 rounded-lg border border-outline-gray-1 px-3 pb-3"
      >
        <legend class="px-1">
          <Checkbox
            v-model="draft.showSignatures"
            :label="t('payroll.showSignatureSection')"
          />
        </legend>
        <div class="grid gap-x-4 gap-y-2 pt-1 sm:grid-cols-2">
          <Checkbox
            v-for="key in payrollRegisterSignatureKeys"
            :key="key"
            v-model="draft.signatures[key]"
            :label="t(`payroll.${key}`)"
            :disabled="!draft.showSignatures"
          />
        </div>
      </fieldset>
    </form>
    <template #footer>
      <div class="grid w-full grid-cols-2 gap-2 sm:flex sm:justify-end">
        <Button size="lg" :label="t('common.cancel')" @click="$emit('close')" />
        <Button
          type="submit"
          :form="formId"
          size="lg"
          variant="solid"
          :label="t('common.save')"
        />
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Button, Checkbox } from "frappe-ui";
import { reactive, useId } from "vue";
import { useI18n } from "vue-i18n";
import ModalPanel from "../../../../components/ModalPanel.vue";
import type { PayrollRegisterPrintSettings } from "../../composables/usePayrollRegisterPrintSettings";
import { payrollRegisterSignatureKeys } from "../../payrollPresentation";
import PayrollPrintComponentPicker from "./PayrollPrintComponentPicker.vue";

const props = defineProps<{
  settings: PayrollRegisterPrintSettings;
  components: { code: string; label: string }[];
}>();
const emit = defineEmits<{ save: [PayrollRegisterPrintSettings]; close: [] }>();
const { t } = useI18n();
const formId = useId();
const draft = reactive({
  ...props.settings,
  signatures: { ...props.settings.signatures },
});

function submit() {
  emit("save", { ...draft });
  emit("close");
}
</script>
