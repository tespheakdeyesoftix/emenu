<template>
  <ModalPanel
    :open="open"
    :title="title"
    size="large"
    mobile-fullscreen
    @close="$emit('close')"
  >
    <div :aria-busy="loading" class="space-y-4">
      <div
        class="grid gap-3 sm:max-w-3xl sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_auto] sm:items-end"
      >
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
        <Popover v-if="sectionOptions?.length">
          <template #trigger
            ><Button
              variant="outline"
              size="lg"
              icon-left="lucide-panels-top-left"
              :disabled="loading || printing"
              >{{ t("operations.report.showSections") }}</Button
            ></template
          >
          <div class="grid max-h-[65dvh] min-w-64 gap-4 overflow-auto p-4">
            <Switch
              v-for="section in sectionOptions"
              :key="section.key"
              :model-value="section.visible"
              :label="section.label"
              :disabled="printing || section.disabled"
              @update:model-value="
                $emit('section', section.key, Boolean($event))
              "
            />
          </div>
        </Popover>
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
  Popover,
  Switch,
  Select,
  type SelectOption,
} from "frappe-ui";
import { Printer } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import ModalPanel from "../../../components/ModalPanel.vue";
import type { OperationSummaryPaper } from "../services/operationSummaryDocument";
import type { OperationReportType } from "../../../../../../shared/posOperations";
import type { OperationSummarySection } from "../services/operationSummaryPreferences";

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
  sectionOptions?: {
    key: OperationSummarySection;
    label: string;
    visible: boolean;
    disabled: boolean;
  }[];
}>();
defineEmits<{
  close: [];
  print: [];
  retry: [];
  section: [key: OperationSummarySection, visible: boolean];
}>();
const { t } = useI18n();
</script>
