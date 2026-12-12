<template>
  <ModalPanel
    :open="true"
    :title="t('payroll.print')"
    size="large"
    mobile-fullscreen
    @close="$emit('close')"
  >
    <Tabs :model-value="type" @update:model-value="selectReport">
      <div class="mb-4 overflow-x-auto pb-1">
        <TabList
          variant="underline"
          size="md"
          :aria-label="t('payroll.reportType')"
        >
          <TabTrigger
            v-for="option in options"
            :key="option.value"
            :value="option.value"
            :label="option.label"
          />
        </TabList>
      </div>
      <TabPanel :value="type">
        <Alert v-if="error" theme="red" :title="error" />
        <LoadingText v-if="loading" :text="t('common.loading')" class="py-12" />
        <ReportEmloyeePaySlip
          v-else-if="type === 'payslip' && data"
          ref="payslipReport"
          :data="data"
          :locale="reportLocale"
          :translate="translateReport"
        />
        <iframe
          v-else-if="preview"
          :title="title"
          :srcdoc="preview"
          sandbox="allow-same-origin"
          class="block h-[62vh] min-h-72 w-full rounded-lg border border-outline-gray-1 bg-white"
        />
        <Button
          v-else-if="error"
          :label="t('common.tryAgain')"
          class="mt-3"
          @click="load"
        />
        <p v-else class="text-sm text-ink-gray-6">
          {{ t("payroll.noAcknowledgments") }}
        </p>
      </TabPanel>
    </Tabs>
    <PayrollRegisterSettingsDialog
      v-if="reportSettingsOpen && type === 'register'"
      :settings="registerSettings"
      :components="registerComponents"
      @save="saveRegisterSettings"
      @close="reportSettingsOpen = false"
    />
    <PaymentAcknowledgmentPrintSettings
      v-if="reportSettingsOpen && type === 'acknowledgment'"
      :settings="acknowledgmentSettings"
      :employees="acknowledgmentEmployees"
      @save="saveAcknowledgmentSettings"
      @close="reportSettingsOpen = false"
    />
    <template #footer>
      <div class="flex flex-wrap items-center justify-end gap-2">
        <div class="mr-auto flex flex-wrap items-center gap-2">
          <Select
            v-model="reportLocale"
            :options="reportLanguages"
            :aria-label="t('payroll.reportLanguage')"
            variant="outline"
            side="top"
            align="start"
            :disabled="printing"
          />
          <Button
            v-if="type === 'payslip' && data && !loading"
            variant="outline"
            icon-left="lucide-settings"
            :label="t('payroll.payslipReport.settings')"
            :disabled="printing"
            aria-haspopup="dialog"
            @click="payslipReport?.openSettings()"
          />
          <Button
            v-if="type !== 'payslip' && data && !loading"
            variant="outline"
            icon-left="lucide-settings"
            :label="t('payroll.printSettings')"
            :disabled="printing"
            aria-haspopup="dialog"
            @click="reportSettingsOpen = true"
          />
        </div>
        <div class="flex flex-wrap justify-end gap-2">
          <Button :label="t('common.close')" @click="$emit('close')" />
          <Button
            variant="solid"
            icon-left="lucide-printer"
            :label="t('payroll.print')"
            :disabled="!canPrint || loading"
            :loading="printing"
            @click="printSelectedReport"
          />
        </div>
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import {
  Alert,
  Button,
  LoadingText,
  Select,
  TabList,
  TabPanel,
  Tabs,
  TabTrigger,
} from "frappe-ui";
import { ref, useTemplateRef } from "vue";
import { useI18n } from "vue-i18n";
import type { PayrollRun } from "../../../../../../shared/employeePayroll";
import ModalPanel from "../../../components/ModalPanel.vue";
import { usePayrollPrint } from "../composables/usePayrollPrint";
import ReportEmloyeePaySlip from "../reports/ReportEmloyeePaySlip.vue";
import PaymentAcknowledgmentPrintSettings from "../reports/components/PaymentAcknowledgmentPrintSettings.vue";
import PayrollRegisterSettingsDialog from "../reports/components/PayrollRegisterSettingsDialog.vue";

const props = defineProps<{ run: PayrollRun }>();
defineEmits<{ close: [] }>();
const { t } = useI18n();
const reportLanguages = [
  { value: "en", label: "English" },
  { value: "km", label: "ខ្មែរ" },
];
const payslipReport =
  useTemplateRef<InstanceType<typeof ReportEmloyeePaySlip>>("payslipReport");
const reportSettingsOpen = ref(false);
const {
  type,
  reportLocale,
  translateReport,
  data,
  register: {
    settings: registerSettings,
    components: registerComponents,
    saveSettings: saveRegisterSettings,
  },
  acknowledgment: {
    settings: acknowledgmentSettings,
    employeeOptions: acknowledgmentEmployees,
    saveSettings: saveAcknowledgmentSettings,
  },
  options,
  title,
  preview,
  canPrint,
  loading,
  printing,
  error,
  load,
  print,
} = usePayrollPrint(props);

function selectReport(value: string | number | undefined) {
  if (printing.value) return;
  if (
    value === "register" ||
    value === "acknowledgment" ||
    value === "payslip"
  ) {
    if (value !== type.value) reportSettingsOpen.value = false;
    type.value = value;
  }
}

function printSelectedReport() {
  void print(() => payslipReport.value?.printDocument() ?? "");
}
</script>
