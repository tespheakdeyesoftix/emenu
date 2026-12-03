<template>
  <div
    v-if="quoteError || !fieldsValid || (selectedLines.length && !linesValid)"
    class="space-y-2"
  >
    <p
      v-if="selectedLines.length && !linesValid"
      class="m-0 text-sm text-ink-amber-4"
    >
      {{ t("saleForm.completeItems") }}
    </p>
    <p v-if="!fieldsValid" class="m-0 text-sm text-ink-amber-4">
      {{ t("saleForm.completeFields") }}
    </p>
    <Alert v-if="quoteError" theme="red" :title="quoteError" role="alert" />
    <Button
      v-if="quoteError"
      type="button"
      variant="subtle"
      @click="refreshQuote"
      >{{ t("common.tryAgain") }}</Button
    >
  </div>
</template>
<script setup lang="ts">
import { Alert, Button } from "frappe-ui";
import { useSaleFormContext } from "../../composables/useSaleForm";
const { t, quoteError, fieldsValid, linesValid, selectedLines, refreshQuote } =
  useSaleFormContext();
</script>
