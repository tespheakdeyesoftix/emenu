<template>
  <component
    :is="mobile ? BottomSheet : ModalPanel"
    v-if="paymentEditorOpen"
    :open="true"
    :title="
      t(editingPaymentKey ? 'saleForm.editPayment' : 'saleForm.addPayment')
    "
    @close="closePaymentEditor"
    @update:open="!$event && closePaymentEditor()"
  >
    <div
      data-no-sheet-drag
      :class="{ 'px-5 pb-[max(1.25rem,env(safe-area-inset-bottom))]': mobile }"
    >
      <div
        class="mb-5 flex items-center justify-between rounded-lg bg-surface-gray-1 px-4 py-3"
      >
        <span class="text-sm text-ink-gray-6">{{
          t("saleForm.balanceDue")
        }}</span>
        <span class="text-lg font-semibold tabular-nums text-ink-gray-9">{{
          money(paymentEditorBalance)
        }}</span>
      </div>
      <form
        v-if="paymentDraft"
        id="sale-payment-editor"
        class="space-y-4"
        @submit.prevent="applyPayment"
      >
        <Select
          :model-value="paymentDraft.paymentTypeId"
          :options="paymentChoices"
          :label="t('saleForm.paymentMethod')"
          variant="outline"
          size="lg"
          required
          @update:model-value="
            changePaymentType(paymentDraft, String($event || ''))
          "
        />
        <div class="grid grid-cols-[minmax(0,1fr)_6.5rem] items-start gap-3">
          <TextInput
            v-model="paymentDraft.amount"
            type="number"
            :min="paymentDraft.currency === 'USD' ? '0.01' : '1'"
            :step="paymentDraft.currency === 'USD' ? '0.01' : '1'"
            :label="t('saleDetail.invoiceAmount')"
            variant="outline"
            size="lg"
            required
            class="[&_input]:tabular-nums"
          />
          <Select
            :model-value="paymentDraft.currency"
            :options="['USD', 'KHR']"
            :label="t('sales.columns.currency')"
            variant="outline"
            size="lg"
            :disabled="paymentCurrencyFixed"
            @update:model-value="
              changePaymentCurrency(paymentDraft, String($event))
            "
          />
        </div>
        <Button
          type="button"
          variant="ghost"
          size="sm"
          @click="fillPaymentBalance"
          >{{ t("saleForm.useBalance") }}</Button
        >
        <div class="grid items-start gap-4 sm:grid-cols-2">
          <DatePicker
            v-model="paymentDraft.paymentDate"
            :open-on-focus="false"
            :label="t('saleForm.paymentDate')"
            format="DD/MM/YYYY"
            placeholder="DD/MM/YYYY"
            variant="outline"
            size="md"
            :clearable="false"
            required
          />
          <TextInput
            v-model="paymentDraft.reference"
            :label="t('saleForm.paymentReference')"
            :placeholder="t('saleForm.optional')"
            variant="outline"
            size="md"
            :maxlength="160"
          />
        </div>
        <Alert
          v-if="paymentExceedsBalance"
          theme="amber"
          :title="t('saleForm.paymentOverBalance')"
        />
        <p class="m-0 text-xs text-ink-gray-5">
          {{ t("saleForm.paymentDraftHelp") }}
        </p>
        <SalePaymentEditorActions v-if="mobile" />
      </form>
    </div>
    <template v-if="!mobile" #footer><SalePaymentEditorActions /></template>
  </component>
</template>
<script setup lang="ts">
import {
  Alert,
  BottomSheet,
  Button,
  DatePicker,
  Select,
  TextInput,
} from "frappe-ui";
import ModalPanel from "../../../../components/ModalPanel.vue";
import { useSaleFormContext } from "../../composables/useSaleForm";
import SalePaymentEditorActions from "./SalePaymentEditorActions.vue";
const {
  t,
  mobile,
  paymentEditorOpen,
  editingPaymentKey,
  paymentDraft,
  paymentChoices,
  paymentCurrencyFixed,
  paymentEditorBalance,
  paymentExceedsBalance,
  money,
  closePaymentEditor,
  applyPayment,
  changePaymentType,
  changePaymentCurrency,
  fillPaymentBalance,
} = useSaleFormContext();
</script>
