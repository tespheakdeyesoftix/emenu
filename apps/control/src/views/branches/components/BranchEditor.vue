<template>
  <ModalPanel
    :open="true"
    :title="record?.branch.name || t('branches.title')"
    size="large"
    mobile-fullscreen
    fit-viewport
    :close-on-backdrop="!saving"
    @close="requestClose"
  >
    <LoadingText
      v-if="loading"
      :text="t('common.loading')"
      class="py-10"
      role="status"
    />
    <Alert
      v-else-if="error"
      theme="red"
      :title="error"
      :primary-action="{ label: t('common.tryAgain'), onClick: load }"
    />
    <form
      v-else-if="record && settings && information"
      id="branch-settings-form"
      novalidate
      @submit.prevent="save"
    >
      <SettingsTabs v-model="tab" :tabs="tabs" :label="t('branches.title')">
        <TabPanel
          value="info"
          as="section"
          :force-mount="true"
          class="data-[state=inactive]:hidden"
        >
          <BranchInfo
            v-model="information"
            :branch="record.branch"
            :disabled="saving || store.isReadOnly"
          />
        </TabPanel>
        <TabPanel
          value="tax"
          as="section"
          :force-mount="true"
          class="space-y-4 data-[state=inactive]:hidden"
        >
          <p class="m-0 text-sm text-ink-gray-6">{{ t("branches.taxHelp") }}</p>
          <Alert
            v-if="taxModeRequired"
            theme="amber"
            :title="t('branches.taxModeRequired')"
          />
          <fieldset
            :disabled="saving || store.isReadOnly"
            class="m-0 min-w-0 border-0 p-0"
          >
            <PosTaxRulesEditor
              v-model="settings.tax_rules"
              v-model:default-rule-id="settings.default_tax_rule_id"
              :tax-modes="branchTaxModes"
              :mode-placeholder="t('branches.chooseTaxMode')"
            />
          </fieldset>
        </TabPanel>
      </SettingsTabs>
      <Alert
        v-if="saveError"
        class="mt-4"
        theme="red"
        :title="saveError"
        role="alert"
      />
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button variant="subtle" :disabled="saving" @click="requestClose">{{
          t("common.close")
        }}</Button>
        <Button
          v-if="record && !error"
          variant="solid"
          type="submit"
          form="branch-settings-form"
          :loading="saving"
          :disabled="loading || !dirty || store.isReadOnly"
          >{{ t("common.save") }}</Button
        >
      </div>
    </template>
  </ModalPanel>
  <ModalPanel
    :open="discardOpen"
    :title="t('saleForm.discardTitle')"
    @close="discardOpen = false"
  >
    <p>{{ t("saleForm.discardHelp") }}</p>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button variant="subtle" @click="discardOpen = false">{{
          t("saleForm.keepEditing")
        }}</Button>
        <Button variant="solid" theme="red" @click="emit('close')">{{
          t("saleForm.discard")
        }}</Button>
      </div>
    </template>
  </ModalPanel>
</template>
<script setup lang="ts">
import { Alert, Button, LoadingText, TabPanel } from "frappe-ui";
import ModalPanel from "../../../components/ModalPanel.vue";
import SettingsTabs from "../../../components/SettingsTabs.vue";
import PosTaxRulesEditor from "../../../components/PosTaxRulesEditor.vue";
import BranchInfo from "./BranchInfo.vue";
import { useBranchEditor } from "../composables/useBranchEditor";
import type { BranchSummary } from "../branch";
import { branchTaxModes } from "../../../../../../shared/branchTaxSettings";

const props = defineProps<{ branchId: string; initialTab?: "info" | "tax" }>();
const emit = defineEmits<{ close: []; saved: [branch: BranchSummary] }>();
const {
  t,
  store,
  record,
  settings,
  information,
  loading,
  saving,
  error,
  saveError,
  tab,
  tabs,
  dirty,
  taxModeRequired,
  discardOpen,
  load,
  save,
  requestClose,
} = useBranchEditor(
  props.branchId,
  () => emit("close"),
  (branch) => emit("saved", branch),
  props.initialTab,
);
</script>
