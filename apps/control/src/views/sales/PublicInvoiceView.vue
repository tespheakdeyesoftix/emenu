<template>
  <main class="min-h-screen bg-surface-gray-1 p-3 sm:p-6">
    <div
      class="mx-auto max-w-6xl rounded-xl border border-outline-gray-2 bg-surface-white p-3 sm:p-5"
    >
      <div v-if="loading" class="py-20 text-center">
        <LoadingText :text="t('common.loading')" />
      </div>
      <div v-else-if="error || !snapshot" class="space-y-4 py-16 text-center">
        <h1 class="text-xl-semibold">{{ t("invoicePreview.unavailable") }}</h1>
        <p class="text-sm text-ink-gray-5">
          {{ t("invoicePreview.unavailableHelp") }}
        </p>
        <Button variant="subtle" @click="load">{{
          t("common.tryAgain")
        }}</Button>
      </div>
      <ComInvoicePreviewContent v-else :snapshot="snapshot" public-mode />
    </div>
  </main>
</template>
<script setup lang="ts">
import { Button, LoadingText } from "frappe-ui";
import { useI18n } from "vue-i18n";
import { usePublicInvoice } from "./composables/usePublicInvoice";
import ComInvoicePreviewContent from "./component/ComInvoicePreviewContent.vue";
const { t } = useI18n();
const { snapshot, loading, error, load } = usePublicInvoice();
</script>
