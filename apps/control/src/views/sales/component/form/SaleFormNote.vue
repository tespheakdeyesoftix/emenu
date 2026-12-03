<template>
  <Textarea
    v-model="draft.note"
    :label="t('saleForm.saleNote')"
    :placeholder="t('saleForm.notePlaceholder')"
    variant="outline"
    :rows="3"
    :maxlength="500"
    :disabled="disabled"
  />
</template>
<script setup lang="ts">
import { Textarea } from "frappe-ui";
import { useSaleFormContext } from "../../composables/useSaleForm";
const { t, draft, disabled } = useSaleFormContext();
</script>
