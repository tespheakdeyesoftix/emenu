<template>
  <div class="flex w-full flex-wrap items-center justify-between gap-3">
    <div v-if="!startWithPayment" class="flex items-center gap-1">
      <Dropdown :options="secondaryActions">
        <template #trigger
          ><Button
            type="button"
            variant="ghost"
            :disabled="saving || printLoading"
          >
            <template #prefix><Ellipsis :size="16" /></template
            >{{ t("common.moreActions") }}
          </Button></template
        >
      </Dropdown>
      <Dropdown :options="formPrintOptions" align="start">
        <template #trigger
          ><Button
            type="button"
            variant="ghost"
            :loading="printLoading"
            :disabled="!canSave || printLoading"
          >
            <template #prefix><Printer :size="16" /></template
            >{{ t("saleDetail.print") }}
            <template #suffix><ChevronDown :size="14" /></template> </Button
        ></template>
      </Dropdown>
    </div>
    <div class="ml-auto flex w-full gap-2 sm:w-auto">
      <Button
        v-if="!startWithPayment"
        type="button"
        variant="outline"
        size="lg"
        :disabled="!canSave"
        class="flex-1 sm:flex-none"
        @click="saveAndNew"
        >{{ t("saleForm.saveAndNew") }}</Button
      >
      <Button
        type="submit"
        form="admin-sale-form"
        variant="solid"
        size="lg"
        :loading="saving"
        :disabled="!canSave || (startWithPayment && !recordingPayment)"
        class="flex-1 sm:flex-none"
        >{{ submitLabel }}</Button
      >
    </div>
  </div>
</template>
<script setup lang="ts">
import { Button, Dropdown } from "frappe-ui";
import { ChevronDown, Ellipsis, Printer } from "lucide-vue-next";
import { computed } from "vue";
import { useSaleFormContext } from "../../composables/useSaleForm";
const {
  t,
  secondaryActions,
  formPrintOptions,
  saving,
  printLoading,
  canSave,
  editing,
  startWithPayment,
  recordingPayment,
  closesSale,
  saveAndNew,
} = useSaleFormContext();
const submitLabel = computed(() => {
  if (closesSale.value) return t("saleForm.savePaymentAndClose");
  if (startWithPayment.value) return t("saleForm.savePayment");
  return t(editing.value ? "saleForm.saveChanges" : "saleForm.createSale");
});
</script>
