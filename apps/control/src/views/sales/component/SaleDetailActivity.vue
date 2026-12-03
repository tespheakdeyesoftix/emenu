<template>
  <section
    v-if="activity && (activity.attachments.length || activity.comments.length)"
    class="space-y-4 rounded-xl border border-outline-gray-1 p-4"
  >
    <div v-if="activity.attachments.length" class="space-y-3">
      <h3 class="m-0 text-base-semibold">{{ t("saleForm.attachments") }}</h3>
      <SaleAttachmentsList :attachments="activity.attachments" />
    </div>
    <div v-if="activity.comments.length" class="space-y-3">
      <h3 class="m-0 text-base-semibold">{{ t("saleForm.comments") }}</h3>
      <SaleCommentsList :comments="activity.comments" :timezone="timezone" />
    </div>
  </section>
</template>
<script setup lang="ts">
import { useI18n } from "vue-i18n";
import type { SaleActivity } from "../../../../../../shared/saleActivity";
import SaleAttachmentsList from "./form/SaleAttachmentsList.vue";
import SaleCommentsList from "./form/SaleCommentsList.vue";
defineProps<{ activity?: SaleActivity; timezone: string }>();
const { t } = useI18n();
</script>
