<template>
  <div class="flex w-full flex-wrap items-center justify-between gap-3">
    <div class="flex items-center gap-1">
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
        :disabled="!canSave"
        class="flex-1 sm:flex-none"
        >{{
          t(editing ? "saleForm.saveChanges" : "saleForm.createSale")
        }}</Button
      >
    </div>
  </div>
</template>
<script setup lang="ts">
import { Button, Dropdown } from "frappe-ui";
import { ChevronDown, Ellipsis, Printer } from "lucide-vue-next";
import { useSaleFormContext } from "../../composables/useSaleForm";
const {
  t,
  secondaryActions,
  formPrintOptions,
  saving,
  printLoading,
  canSave,
  editing,
  saveAndNew,
} = useSaleFormContext();
</script>
