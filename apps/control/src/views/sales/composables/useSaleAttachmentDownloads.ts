import { ref } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../../stores/admin";
import type { SaleAttachment } from "../../../../../../shared/saleActivity";

export function useSaleAttachmentDownloads() {
  const store = useAdminStore();
  const { t } = useI18n();
  const downloadingAttachment = ref("");
  const downloadError = ref("");
  async function downloadAttachment(file: SaleAttachment) {
    if (downloadingAttachment.value) return;
    downloadingAttachment.value = file.id;
    downloadError.value = "";
    try {
      const blob = await store.request(
        `/api/admin/pos/sales/attachments/${encodeURIComponent(file.id)}`,
        undefined,
        "blob",
      );
      const url = URL.createObjectURL(blob);
      const link = document.createElement("a");
      link.href = url;
      link.download = file.name;
      link.click();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
    } catch (cause) {
      downloadError.value =
        cause instanceof Error
          ? cause.message
          : t("saleForm.attachmentDownloadFailed");
    } finally {
      downloadingAttachment.value = "";
    }
  }
  function attachmentSize(bytes: number) {
    return bytes < 1024 * 1024
      ? `${Math.max(1, Math.ceil(bytes / 1024))} KB`
      : `${(bytes / 1024 / 1024).toFixed(1)} MB`;
  }
  return {
    downloadingAttachment,
    downloadError,
    downloadAttachment,
    attachmentSize,
  };
}
