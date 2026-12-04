<template>
  <ModalPanel
    :open="open"
    :title="title"
    size="wide"
    mobile-fullscreen
    fit-viewport
    :close-on-backdrop="!saving && !printLoading"
    @close="requestClose"
  >
    <div :aria-busy="loading || contextLoading" class="space-y-4">
      <LoadingText
        v-if="loading"
        :text="t('common.loading')"
        class="py-12"
        role="status"
      />
      <div v-else-if="error" class="space-y-4 py-6">
        <Alert theme="red" :title="error" />
        <Button variant="subtle" @click="load">{{
          t("common.tryAgain")
        }}</Button>
      </div>
      <template v-else>
        <Alert v-if="blocked" theme="amber" :title="blocked" />
        <Alert
          v-if="!options.branches.length"
          theme="amber"
          :title="t('saleForm.noBranches')"
        />
        <form
          id="admin-sale-form"
          class="overflow-hidden rounded-xl border border-outline-gray-2 bg-surface-white"
          @submit.prevent="submit"
        >
          <SaleFormHeader />
          <div class="space-y-5 p-4 sm:p-5">
            <SaleFormBasics />
            <SaleFormFields />
            <SaleItemsTable />
            <div
              class="grid items-start gap-6 border-t border-outline-gray-1 pt-5 lg:grid-cols-[minmax(0,1fr)_19rem]"
            >
              <div class="min-w-0 space-y-5">
                <SalePayments />
                <SaleFormNote />
                <SaleFormActivity />
              </div>
              <SaleFormSummary />
            </div>
            <SaleFormFeedback />
          </div>
        </form>
        <Alert v-if="saveError" theme="red" :title="saveError" role="alert" />
        <Alert v-if="printError" theme="red" :title="printError" role="alert" />
      </template>
    </div>
    <template #footer>
      <SaleFormActions />
    </template>
  </ModalPanel>
  <SaleItemEditor />
  <SalePaymentEditor />
  <BranchEditor
    v-if="branchTaxEditorOpen"
    :branch-id="draft.branchId"
    initial-tab="tax"
    @saved="refreshBranchTaxSettings"
    @close="branchTaxEditorOpen = false"
  />
  <ComInvoicePreview
    v-if="previewSnapshot"
    :snapshot="previewSnapshot"
    @close="closePreview"
  />
  <ComSaleDetail
    v-if="linkedSaleId"
    :sale-id="linkedSaleId"
    @select="openLinkedSale"
    @close="closeLinkedSale"
  />
  <ModalPanel
    :open="discardOpen"
    :title="t('saleForm.discardTitle')"
    @close="discardOpen = false"
  >
    <p class="m-0 text-base text-ink-gray-7">{{ t("saleForm.discardHelp") }}</p>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button variant="subtle" @click="discardOpen = false">{{
          t("saleForm.keepEditing")
        }}</Button>
        <Button variant="solid" theme="red" @click="discard">{{
          t("saleForm.discard")
        }}</Button>
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Button, LoadingText } from "frappe-ui";
import ModalPanel from "../../../components/ModalPanel.vue";
import { useSaleForm, type SaleFormProps } from "../composables/useSaleForm";
import SaleFormHeader from "./form/SaleFormHeader.vue";
import SaleFormActions from "./form/SaleFormActions.vue";
import SaleFormBasics from "./form/SaleFormBasics.vue";
import SaleFormFields from "./form/SaleFormFields.vue";
import SaleItemsTable from "./form/SaleItemsTable.vue";
import SaleFormSummary from "./form/SaleFormSummary.vue";
import SalePayments from "./form/SalePayments.vue";
import SaleFormNote from "./form/SaleFormNote.vue";
import SaleFormActivity from "./form/SaleFormActivity.vue";
import BranchEditor from "../../branches/components/BranchEditor.vue";
import SalePaymentEditor from "./form/SalePaymentEditor.vue";
import SaleFormFeedback from "./form/SaleFormFeedback.vue";
import SaleItemEditor from "./form/SaleItemEditor.vue";
import ComInvoicePreview from "./ComInvoicePreview.vue";
import ComSaleDetail from "./ComSaleDetail.vue";

const props = withDefaults(defineProps<SaleFormProps>(), { open: true });
const emit = defineEmits<{ close: []; saved: [id: string] }>();
const {
  t,
  title,
  options,
  loading,
  contextLoading,
  error,
  saveError,
  saving,
  blocked,
  discardOpen,
  load,
  submit,
  printLoading,
  printError,
  draft,
  branchTaxEditorOpen,
  refreshBranchTaxSettings,
  previewSnapshot,
  closePreview,
  linkedSaleId,
  openLinkedSale,
  closeLinkedSale,
  requestClose,
  discard,
} = useSaleForm(props, emit);
</script>
