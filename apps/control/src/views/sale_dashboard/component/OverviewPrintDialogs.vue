<template>
  <Dialog
    v-model:open="flow.optionsOpen"
    :title="t('overviewPrint.options')"
    size="2xl"
    @after-leave="flow.restoreFocus"
  >
    <p class="mb-5 text-sm text-ink-gray-5">{{ t("overviewPrint.help") }}</p>
    <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
      <Switch
        v-for="section in flow.sections"
        :key="section.key"
        v-model="flow.selected[section.key]"
        :label="section.label"
      />
    </div>
    <p v-if="!flow.canPreview" role="alert" class="mt-5 text-sm text-amber-700">
      {{ t("overviewPrint.selectSection") }}
    </p>
    <div class="mt-6 flex justify-end gap-2">
      <Button variant="outline" @click="flow.closeOptions">{{
        t("common.cancel")
      }}</Button><Button
        variant="solid"
        icon-left="lucide-file-search"
        :disabled="!flow.canPreview"
        @click="flow.openPreview"
        >{{ t("overviewPrint.preview") }}</Button
      >
    </div>
  </Dialog>
  <ModalPanel
    :open="flow.previewOpen"
    :title="t('overviewPrint.preview')"
    size="wide"
    fit-viewport
    mobile-fullscreen
    @close="flow.closePreview"
  >
    <Alert v-if="flow.error" theme="red" :title="flow.error" class="mb-3" />
    <LoadingText
      v-if="flow.preparing || (!flow.ready && !flow.error)"
      :text="t('saleSummary.print.preparing')"
      class="py-4"
    />
    <iframe
      v-if="flow.previewHtml"
      :srcdoc="flow.previewHtml"
      sandbox="allow-same-origin"
      :title="flow.title"
      class="h-[68dvh] w-full rounded-lg border border-black/10 bg-slate-100"
      @load="flow.previewLoaded"
    />
    <template #footer
      ><div class="flex flex-wrap justify-end gap-2">
        <Button
          variant="outline"
          icon-left="lucide-sliders-horizontal"
          :disabled="flow.printing"
          @click="flow.backToOptions"
          >{{ t("overviewPrint.changeOptions") }}</Button><Button
          variant="outline"
          @click="flow.closePreview"
          >{{ t("common.close") }}</Button
        ><Button
          variant="solid"
          icon-left="lucide-printer"
          :loading="flow.printing"
          :disabled="!flow.ready || flow.preparing"
          @click="flow.printDocument"
          >{{ t("saleSummary.print.action") }}</Button
        >
      </div></template
    >
  </ModalPanel>
</template>
<script setup lang="ts">
import { Alert, Button, Dialog, LoadingText, Switch } from "frappe-ui";
import { useI18n } from "vue-i18n";
import ModalPanel from "../../../components/ModalPanel.vue";
import type { OverviewPrintFlow } from "../composables/useOverviewPrint";
defineProps<{ flow: OverviewPrintFlow }>();
const { t } = useI18n();
</script>
