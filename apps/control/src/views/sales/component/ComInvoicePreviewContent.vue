<template>
  <div class="space-y-4">
    <div
      class="sticky top-0 z-10 flex flex-wrap items-center justify-between gap-3 bg-surface-white pb-3"
    >
      <Select
        v-if="!publicMode"
        v-model="format"
        :options="formats"
        :disabled="Boolean(busy)"
        :aria-label="t('invoicePreview.format')"
        class="w-40"
      />
      <div class="flex flex-wrap items-center gap-2">
        <Button
          variant="solid"
          :loading="busy === 'print'"
          :disabled="Boolean(busy)"
          @click="action('print')"
          ><template #prefix><Printer :size="16" /></template
          >{{ t("saleDetail.print") }}</Button
        >
        <Button
          variant="subtle"
          :loading="busy === 'pdf'"
          :disabled="Boolean(busy)"
          @click="action('pdf')"
          ><template #prefix><FileDown :size="16" /></template>PDF</Button
        >
        <Button
          variant="subtle"
          :loading="busy === 'xlsx'"
          :disabled="Boolean(busy)"
          @click="action('xlsx')"
          ><template #prefix><Sheet :size="16" /></template>Excel</Button
        >
        <Button
          v-if="!publicMode"
          variant="subtle"
          :aria-expanded="shareOpen"
          @click="shareOpen = !shareOpen"
          ><template #prefix><Share2 :size="16" /></template
          >{{ t("invoicePreview.share") }}</Button
        >
        <Button variant="ghost" @click="fitWidth = !fitWidth">{{
          fitWidth ? "100%" : t("invoicePreview.fitWidth")
        }}</Button>
      </div>
    </div>
    <Alert v-if="error" theme="red" :title="error" />
    <ComInvoiceSharePanel
      v-if="shareOpen && !publicMode"
      :snapshot="snapshot"
    />
    <div
      ref="viewport"
      class="w-full overflow-auto rounded-xl border border-outline-gray-2 bg-surface-gray-2"
    >
      <div class="mx-auto bg-white shadow-sm" :style="paperStyle">
        <iframe
          ref="frame"
          :srcdoc="html"
          :title="t('invoicePreview.title')"
          :style="frameStyle"
          class="block border-0 bg-white"
          sandbox="allow-same-origin"
          referrerpolicy="no-referrer"
          @load="frameLoaded"
        />
      </div>
    </div>
    <Teleport to="body"
      ><div
        ref="root"
        aria-hidden="true"
        class="pointer-events-none fixed top-0 -left-[100000px] w-[210mm]"
      >
        <component
          :is="invoiceComponent"
          :detail="snapshot.detail"
          :business="snapshot.business"
          :locale="snapshot.locale"
        /></div
    ></Teleport>
  </div>
</template>
<script setup lang="ts">
import { Alert, Button, Select } from "frappe-ui";
import { FileDown, Printer, Share2, Sheet } from "lucide-vue-next";
import type { InvoiceSnapshot } from "../invoiceDocument";
import { useInvoicePreview } from "../composables/useInvoicePreview";
import ComInvoiceSharePanel from "./ComInvoiceSharePanel.vue";
const props = withDefaults(
  defineProps<{ snapshot: InvoiceSnapshot; publicMode?: boolean }>(),
  { publicMode: false },
);
const {
  t,
  format,
  snapshot,
  formats,
  invoiceComponent,
  root,
  viewport,
  frame,
  html,
  error,
  busy,
  shareOpen,
  fitWidth,
  frameStyle,
  paperStyle,
  frameLoaded,
  action,
} = useInvoicePreview(props);
</script>
