<template>
  <div class="space-y-2">
    <ul v-if="attachments.length" class="m-0 list-none space-y-2 p-0">
      <li
        v-for="file in attachments"
        :key="file.id"
        class="flex min-w-0 items-center gap-2 rounded-lg border border-outline-gray-1 px-3 py-2"
      >
        <Paperclip :size="15" class="shrink-0 text-ink-gray-5" />
        <div class="min-w-0 flex-1">
          <Button
            type="button"
            variant="ghost"
            class="!h-auto max-w-full !justify-start !p-0 text-left"
            :disabled="Boolean(downloadingAttachment)"
            :loading="downloadingAttachment === file.id"
            @click="downloadAttachment(file)"
          >
            <span class="truncate" :title="file.name">{{ file.name }}</span>
          </Button>
          <p class="m-0 mt-1 text-xs text-ink-gray-5">
            {{ attachmentSize(file.size) }}
          </p>
        </div>
        <Button
          v-if="removable"
          type="button"
          variant="ghost"
          :aria-label="t('saleForm.removeAttachment', { name: file.name })"
          :disabled="disabled"
          @click="$emit('remove', file.id)"
          ><X :size="14"
        /></Button>
      </li>
    </ul>
    <Alert v-if="downloadError" theme="red" :title="downloadError" />
  </div>
</template>
<script setup lang="ts">
import { Alert, Button } from "frappe-ui";
import { Paperclip, X } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import type { SaleAttachment } from "../../../../../../../shared/saleActivity";
import { useSaleAttachmentDownloads } from "../../composables/useSaleAttachmentDownloads";
defineProps<{
  attachments: SaleAttachment[];
  removable?: boolean;
  disabled?: boolean;
}>();
defineEmits<{ remove: [id: string] }>();
const { t } = useI18n();
const {
  downloadingAttachment,
  downloadError,
  downloadAttachment,
  attachmentSize,
} = useSaleAttachmentDownloads();
</script>
