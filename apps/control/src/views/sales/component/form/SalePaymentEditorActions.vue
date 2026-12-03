<template>
  <div class="flex w-full justify-end gap-2 pt-2">
    <Button
      type="button"
      variant="subtle"
      size="lg"
      @click="closePaymentEditor"
      >{{ t("common.cancel") }}</Button
    >
    <Button
      type="submit"
      form="sale-payment-editor"
      variant="solid"
      size="lg"
      :disabled="!paymentDraftValid"
    >
      {{
        t(editingPaymentKey ? "saleForm.applyPayment" : "saleForm.addPayment")
      }}
    </Button>
  </div>
</template>
<script setup lang="ts">
import { Button } from "frappe-ui";
import { useSaleFormContext } from "../../composables/useSaleForm";
const { t, closePaymentEditor, paymentDraftValid, editingPaymentKey } =
  useSaleFormContext();
</script>
