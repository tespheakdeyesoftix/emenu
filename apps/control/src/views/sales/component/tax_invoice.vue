<template>
  <ComInvoiceDocument
    :detail="detail"
    :business="business"
    :locale="locale"
    format="tax"
  />
</template>
<script setup lang="ts">
import ComInvoiceDocument from "./ComInvoiceDocument.vue";
import type { InvoiceSourceProps } from "../invoiceDocument";
defineProps<InvoiceSourceProps>();
</script>
