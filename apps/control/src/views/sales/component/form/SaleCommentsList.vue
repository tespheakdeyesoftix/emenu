<template>
  <ul v-if="comments.length" class="m-0 list-none space-y-3 p-0">
    <li
      v-for="comment in comments"
      :key="comment.id"
      class="rounded-lg bg-surface-gray-1 p-3"
    >
      <div class="flex items-start justify-between gap-2">
        <p class="m-0 min-w-0 text-xs text-ink-gray-5">
          <template v-if="'created_at' in comment">
            <span class="font-medium text-ink-gray-7">{{
              comment.created_by_name
            }}</span>
            <span class="mx-1">·</span
            ><time :datetime="comment.created_at">{{
              formatSaleTimestamp(comment.created_at, timezone)
            }}</time>
          </template>
          <span v-else>{{ t("saleForm.commentPending") }}</span>
        </p>
        <Button
          v-if="removablePending && !('created_at' in comment)"
          type="button"
          variant="ghost"
          :disabled="disabled"
          :aria-label="t('saleForm.removeComment')"
          @click="$emit('remove', comment.id)"
          ><X :size="14"
        /></Button>
      </div>
      <p
        class="mb-0 mt-2 whitespace-pre-wrap break-words text-sm text-ink-gray-8"
      >
        {{ comment.text }}
      </p>
    </li>
  </ul>
</template>
<script setup lang="ts">
import { Button } from "frappe-ui";
import { X } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import type {
  SaleComment,
  PendingSaleComment,
} from "../../../../../../../shared/saleActivity";
import { formatSaleTimestamp } from "../../../../utils/salesTable";
defineProps<{
  comments: (SaleComment | PendingSaleComment)[];
  timezone: string;
  removablePending?: boolean;
  disabled?: boolean;
}>();
defineEmits<{ remove: [id: string] }>();
const { t } = useI18n();
</script>
