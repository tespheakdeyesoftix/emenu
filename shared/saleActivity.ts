export const saleAttachmentLimit = 20;
export const saleAttachmentMaxBytes = 10 * 1024 * 1024;
export const saleCommentLimit = 200;
export const saleCommentMaxLength = 2000;

export type SaleAttachment = {
  id: string;
  name: string;
  size: number;
  content_type: string;
  added_at: string;
  added_by: string;
  added_by_name: string;
};
export type PendingSaleComment = { id: string; text: string };
export type SaleComment = PendingSaleComment & {
  created_at: string;
  created_by: string;
  created_by_name: string;
};
export type SaleActivity = {
  attachments: SaleAttachment[];
  comments: SaleComment[];
};

export function readSaleActivity(
  json: string | null | undefined,
): SaleActivity {
  const value = JSON.parse(json || "{}");
  return {
    attachments: Array.isArray(value?.attachments) ? value.attachments : [],
    comments: Array.isArray(value?.comments) ? value.comments : [],
  };
}
