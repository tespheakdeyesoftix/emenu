import { computed, onScopeDispose, ref, watch, type Ref } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../../stores/admin";
import type { SaleFormDraft, SaleFormRecord } from "../saleForm";
import {
  saleAttachmentLimit,
  saleAttachmentMaxBytes,
  saleCommentLimit,
  saleCommentMaxLength,
  type SaleAttachment,
} from "../../../../../../shared/saleActivity";

export function useSaleActivity(
  draft: Ref<SaleFormDraft>,
  record: Ref<SaleFormRecord | null>,
) {
  const store = useAdminStore();
  const { t } = useI18n();
  const activityOpen = ref(false),
    uploadingAttachments = ref(false),
    attachmentError = ref("");
  const commentText = ref("");
  let commentId = crypto.randomUUID();
  let uploadRequest: AbortController | undefined;
  const savedComments = computed(() => record.value?.activity?.comments ?? []);
  const pendingComments = computed(() => [
    ...draft.value.newComments,
    ...(commentText.value.trim()
      ? [{ id: commentId, text: commentText.value.trim() }]
      : []),
  ]);
  const activityPayload = computed(() => ({
    attachment_ids: draft.value.attachments.map((file) => file.id),
    comments: pendingComments.value,
  }));
  const activityValid = computed(
    () =>
      draft.value.attachments.length <= saleAttachmentLimit &&
      savedComments.value.length + pendingComments.value.length <=
        saleCommentLimit &&
      pendingComments.value.every(
        (comment) => comment.text.length <= saleCommentMaxLength,
      ),
  );
  const canAddComment = computed(
    () => Boolean(commentText.value.trim()) && activityValid.value,
  );
  const activityCount = computed(
    () =>
      draft.value.attachments.length +
      savedComments.value.length +
      pendingComments.value.length,
  );
  function addComment() {
    if (!canAddComment.value) return;
    draft.value.newComments.push({
      id: commentId,
      text: commentText.value.trim(),
    });
    commentText.value = "";
    commentId = crypto.randomUUID();
  }
  function removeComment(id: string) {
    draft.value.newComments = draft.value.newComments.filter(
      (comment) => comment.id !== id,
    );
  }
  function removeAttachment(id: string) {
    draft.value.attachments = draft.value.attachments.filter(
      (file) => file.id !== id,
    );
  }
  async function uploadAttachments(event: Event) {
    const picker = event.target as HTMLInputElement;
    const files = Array.from(picker.files ?? []);
    picker.value = "";
    if (!files.length || uploadingAttachments.value) return;
    attachmentError.value = "";
    if (draft.value.attachments.length + files.length > saleAttachmentLimit) {
      attachmentError.value = t("saleForm.attachmentLimit");
      return;
    }
    if (
      files.some((file) => !file.size || file.size > saleAttachmentMaxBytes)
    ) {
      attachmentError.value = t("saleForm.attachmentSizeLimit");
      return;
    }
    const target = draft.value;
    const controller = new AbortController();
    uploadRequest = controller;
    uploadingAttachments.value = true;
    try {
      for (const file of files) {
        const body = new FormData();
        body.append("file", file);
        const attachment: SaleAttachment = await store.request(
          "/api/admin/pos/sales/attachments",
          {
            method: "POST",
            body,
            signal: controller.signal,
          },
        );
        if (controller.signal.aborted || draft.value !== target) return;
        target.attachments.push(attachment);
      }
    } catch (cause) {
      if (!controller.signal.aborted)
        attachmentError.value =
          cause instanceof Error
            ? cause.message
            : t("saleForm.attachmentUploadFailed");
    } finally {
      if (uploadRequest === controller) {
        uploadingAttachments.value = false;
        uploadRequest = undefined;
      }
    }
  }
  watch(
    draft,
    () => {
      uploadRequest?.abort();
      uploadRequest = undefined;
      uploadingAttachments.value = false;
      attachmentError.value = "";
      commentText.value = "";
      commentId = crypto.randomUUID();
    },
    { flush: "sync" },
  );
  onScopeDispose(() => uploadRequest?.abort());
  return {
    activityOpen,
    activityCount,
    uploadingAttachments,
    attachmentError,
    uploadAttachments,
    commentText,
    savedComments,
    activityPayload,
    activityValid,
    canAddComment,
    addComment,
    removeComment,
    removeAttachment,
  };
}
