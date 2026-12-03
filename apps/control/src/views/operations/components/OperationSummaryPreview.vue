<template>
  <ModalPanel
    :open="open"
    :title="title"
    size="large"
    mobile-fullscreen
    @close="$emit('close')"
  >
    <div :aria-busy="loading" class="space-y-4">
      <div class="grid gap-3 sm:max-w-xl sm:grid-cols-2">
        <Select
          v-model="reportType"
          :label="t('operations.report.reportType')"
          :options="reportTypeOptions"
          :disabled="loading || printing"
          size="lg"
          variant="outline"
        />
        <Select
          v-model="paper"
          :label="t('operations.report.paperSize')"
          :options="paperOptions"
          :disabled="loading || printing"
          size="lg"
          variant="outline"
          class="w-full"
        />
      </div>
      <LoadingText
        v-if="loading"
        :text="t('common.loading')"
        role="status"
        class="py-12"
      />
      <Alert v-if="error" theme="red" :title="error" />
      <Button v-if="error && !html" variant="subtle" @click="$emit('retry')">{{
        t("common.tryAgain")
      }}</Button>
      <iframe
        v-if="html && !loading"
        :srcdoc="html"
        :title="title"
        sandbox="allow-same-origin"
        class="mx-auto block h-[65vh] min-h-[320px] w-full rounded-lg border border-outline-gray-1 bg-white"
        :style="{
          maxWidth: paper === 'receipt80' ? 'calc(80mm + 2px)' : undefined,
        }"
      />
    </div>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button variant="subtle" size="lg" @click="$emit('close')">{{
          t("common.close")
        }}</Button>
        <Button
          variant="solid"
          size="lg"
          :loading="printing"
          :disabled="loading || !html"
          @click="$emit('print')"
        >
          <template #prefix><Printer :size="16" /></template
          >{{ t("operations.report.print") }}
        </Button>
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
  type SelectOption,
} from "frappe-ui";
import { Printer } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import ModalPanel from "../../../components/ModalPanel.vue";
import type { OperationSummaryPaper } from "../services/operationSummaryDocument";
import type { OperationReportType } from "../../../../../../shared/posOperations";

const paper = defineModel<OperationSummaryPaper>("paper", { required: true });
const reportType = defineModel<OperationReportType>("reportType", {
  required: true,
});
defineProps<{
  open: boolean;
  title: string;
  html: string;
  loading: boolean;
  printing: boolean;
  error: string;
  paperOptions: SelectOption[];
  reportTypeOptions: SelectOption[];
}>();
defineEmits<{ close: []; print: []; retry: [] }>();
const { t } = useI18n();
</script>
