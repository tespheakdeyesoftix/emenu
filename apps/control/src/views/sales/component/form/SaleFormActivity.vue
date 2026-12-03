<template>
  <section class="rounded-lg border border-outline-gray-1">
    <Button
      type="button"
      variant="ghost"
      class="!h-auto w-full !justify-between !rounded-lg !px-3 !py-3"
      :aria-expanded="activityOpen"
      aria-controls="sale-activity"
      @click="activityOpen = !activityOpen"
    >
      <template #prefix><MessageSquare :size="15" /></template>
      {{ t("saleForm.attachmentsComments")
      }}<span v-if="activityCount" class="ml-1 text-ink-gray-5">{{
        activityCount
      }}</span>
      <template #suffix
        ><ChevronUp v-if="activityOpen" :size="14" /><ChevronDown
          v-else
          :size="14"
      /></template>
    </Button>
    <div
      v-show="activityOpen"
      id="sale-activity"
      class="space-y-5 border-t border-outline-gray-1 p-3 sm:p-4"
    >
      <div class="space-y-3">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h3 class="m-0 text-sm font-medium">
            {{ t("saleForm.attachments") }}
          </h3>
          <Button
            type="button"
            variant="subtle"
            :disabled="
              disabled || draft.attachments.length >= saleAttachmentLimit
            "
            :loading="uploadingAttachments"
            @click="picker?.inputElement?.click()"
            ><template #prefix><Paperclip :size="14" /></template
            >{{ t("saleForm.attachFile") }}</Button
          >
          <TextInput
            ref="picker"
            type="file"
            multiple
            :disabled="disabled"
            class="!hidden"
            tabindex="-1"
            @change="uploadAttachments"
          />
        </div>
        <SaleAttachmentsList
          :attachments="draft.attachments"
          removable
          :disabled="disabled"
          @remove="removeAttachment"
        />
        <p class="m-0 text-xs text-ink-gray-5">
          {{ t("saleForm.attachmentsHelp") }}
        </p>
        <Alert v-if="attachmentError" theme="red" :title="attachmentError" />
      </div>
      <div class="space-y-3 border-t border-outline-gray-1 pt-4">
        <h3 class="m-0 text-sm font-medium">{{ t("saleForm.comments") }}</h3>
        <div
          v-if="savedComments.length || draft.newComments.length"
          class="max-h-72 space-y-3 overflow-y-auto"
        >
          <SaleCommentsList
            :comments="savedComments"
            :timezone="store.business.timezone"
          />
          <SaleCommentsList
            :comments="draft.newComments"
            :timezone="store.business.timezone"
            removable-pending
            :disabled="disabled"
            @remove="removeComment"
          />
        </div>
        <Textarea
          v-model="commentText"
          :placeholder="t('saleForm.commentPlaceholder')"
          :aria-label="t('saleForm.comments')"
          :disabled="disabled"
          :maxlength="saleCommentMaxLength"
          :rows="2"
        />
        <div class="flex flex-wrap items-center justify-between gap-2">
          <p class="m-0 text-xs text-ink-gray-5">
            {{ t("saleForm.activitySaveHelp") }}
          </p>
          <Button
            type="button"
            variant="subtle"
            :disabled="disabled || !canAddComment"
            @click="addComment"
            >{{ t("saleForm.addComment") }}</Button
          >
        </div>
        <Alert
          v-if="!activityValid"
          theme="amber"
          :title="t('saleForm.commentLimit')"
        />
      </div>
    </div>
  </section>
</template>
<script setup lang="ts">
import { useTemplateRef } from "vue";
import { Alert, Button, Textarea, TextInput } from "frappe-ui";
import {
  ChevronDown,
  ChevronUp,
  MessageSquare,
  Paperclip,
} from "lucide-vue-next";
import {
  saleAttachmentLimit,
  saleCommentMaxLength,
} from "../../../../../../../shared/saleActivity";
import { useSaleFormContext } from "../../composables/useSaleForm";
import SaleAttachmentsList from "./SaleAttachmentsList.vue";
import SaleCommentsList from "./SaleCommentsList.vue";
const picker = useTemplateRef<InstanceType<typeof TextInput>>("picker");
const {
  t,
  store,
  draft,
  disabled,
  activityOpen,
  activityCount,
  uploadingAttachments,
  attachmentError,
  commentText,
  savedComments,
  canAddComment,
  activityValid,
  addComment,
  removeComment,
  removeAttachment,
  uploadAttachments,
} = useSaleFormContext();
</script>
