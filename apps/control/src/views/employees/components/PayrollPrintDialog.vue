<template>
  <ModalPanel
    :open="true"
    :title="t('payroll.print')"
    size="large"
    mobile-fullscreen
    @close="$emit('close')"
  >
    <div class="mb-4 grid gap-3 sm:grid-cols-2">
      <Select
        v-model="type"
        :label="t('payroll.reportType')"
        :options="options"
        variant="outline"
        :disabled="printing"
      />
      <Select
        v-if="type === 'acknowledgment'"
        v-model="employee"
        :label="t('employee.name')"
        :options="employeeOptions"
        variant="outline"
        :disabled="loading || printing"
      />
    </div>
    <Alert v-if="error" theme="red" :title="error" />
    <LoadingText v-if="loading" :text="t('common.loading')" class="py-12" />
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
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button :label="t('common.close')" @click="$emit('close')" />
        <Button
          variant="solid"
          icon-left="lucide-printer"
          :label="t('payroll.print')"
          :disabled="!preview || loading"
          :loading="printing"
          @click="print"
        />
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Button, LoadingText, Select } from "frappe-ui";
import { useI18n } from "vue-i18n";
import type { PayrollRun } from "../../../../../../shared/employeePayroll";
import ModalPanel from "../../../components/ModalPanel.vue";
import { usePayrollPrint } from "../composables/usePayrollPrint";

const props = defineProps<{ run: PayrollRun }>();
defineEmits<{ close: [] }>();
const { t } = useI18n();
const {
  type,
  employee,
  options,
  employeeOptions,
  title,
  preview,
  loading,
  printing,
  error,
  load,
  print,
} = usePayrollPrint(props);
</script>
