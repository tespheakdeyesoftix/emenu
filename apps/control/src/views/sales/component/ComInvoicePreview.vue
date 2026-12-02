<template>
  <ModalPanel
    :open="true"
    :title="t('invoicePreview.title')"
    size="wide"
    mobile-fullscreen
    @close="$emit('close')"
    ><ComInvoicePreviewContent :snapshot="snapshot" /><template #footer
      ><Button variant="subtle" @click="$emit('close')">{{
        t("common.close")
      }}</Button></template
    ></ModalPanel
  >
</template>
<script setup lang="ts">
import { Button } from "frappe-ui";
import { useI18n } from "vue-i18n";
import ModalPanel from "../../../components/ModalPanel.vue";
import ComInvoicePreviewContent from "./ComInvoicePreviewContent.vue";
import type { InvoiceSnapshot } from "../invoiceDocument";
defineProps<{ snapshot: InvoiceSnapshot }>();
defineEmits<{ close: [] }>();
const { t } = useI18n();
</script>
