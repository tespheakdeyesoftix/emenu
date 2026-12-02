<template>
  <section class="space-y-3 rounded-xl border border-outline-gray-2 p-4">
    <div class="flex flex-wrap items-start justify-between gap-3">
      <div>
        <h3 class="m-0 text-base-semibold">
          {{ t("invoicePreview.publicLink") }}
        </h3>
        <p class="mb-0 mt-1 text-sm text-ink-gray-5">
          {{ t("invoicePreview.shareHelp") }}
        </p>
      </div>
      <Button variant="solid" :loading="busy" @click="generate">{{
        t("invoicePreview.generateLink")
      }}</Button>
    </div>
    <Alert v-if="error" theme="red" :title="error" />
    <div v-if="url" class="flex items-center gap-2">
      <TextInput
        :model-value="url"
        readonly
        :aria-label="t('invoicePreview.publicLink')"
        class="min-w-0 flex-1"
      /><Button variant="subtle" @click="copy">{{
        t(copied ? "invoicePreview.copied" : "invoicePreview.copyLink")
      }}</Button>
    </div>
    <div v-if="shares.length" class="max-h-48 space-y-2 overflow-auto">
      <div
        v-for="share in shares"
        :key="share.id"
        class="flex items-center justify-between gap-3 rounded-lg bg-surface-gray-1 p-2 text-sm"
      >
        <div>
          {{ label(share) }}
          <p class="m-0 text-xs text-ink-gray-5">
            {{ t("invoicePreview.expires") }} {{ expiry(share.expires_at) }}
          </p>
        </div>
        <Button
          variant="ghost"
          theme="red"
          :disabled="busy"
          @click="revoke(share.id)"
          >{{ t("invoicePreview.revoke") }}</Button
        >
      </div>
    </div>
  </section>
</template>
<script setup lang="ts">
import { Alert, Button, TextInput } from "frappe-ui";
import type { InvoiceSnapshot } from "../invoiceDocument";
import { useInvoiceSharing } from "../composables/useInvoiceSharing";
const props = defineProps<{ snapshot: InvoiceSnapshot }>();
const {
  t,
  shares,
  url,
  error,
  busy,
  copied,
  expiry,
  label,
  generate,
  revoke,
  copy,
} = useInvoiceSharing(props);
</script>
