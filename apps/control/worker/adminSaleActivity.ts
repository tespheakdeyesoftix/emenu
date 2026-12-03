import type { Env } from "./index";
import type { SaleAdmin } from "./adminSaleContext";
import {
  invalid,
  list,
  missing,
  newId,
  object,
  recordId,
  respond,
  sql,
  string,
  type PosContext,
} from "./posApiCore";
import {
  readSaleActivity,
  saleAttachmentLimit,
  saleAttachmentMaxBytes,
  saleCommentLimit,
  saleCommentMaxLength,
  type SaleAttachment,
} from "../../../shared/saleActivity";

const keyFor = (businessId: string, id: string) =>
  `sale-attachments/${businessId}/${id}`;

async function uploadBody(request: Request) {
  const limit = saleAttachmentMaxBytes + 64 * 1024;
  if (!request.headers.get("content-type")?.startsWith("multipart/form-data"))
    invalid("Select an attachment to upload");
  if (Number(request.headers.get("content-length")) > limit)
    invalid("Attachments must be 10 MB or smaller");
  const reader = request.body?.getReader();
  if (!reader) invalid("Select an attachment to upload");
  const chunks: Uint8Array[] = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > limit) {
      await reader.cancel();
      invalid("Attachments must be 10 MB or smaller");
    }
    chunks.push(value);
  }
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  try {
    return await new Request(request.url, {
      method: "POST",
      headers: { "content-type": request.headers.get("content-type")! },
      body: bytes,
    }).formData();
  } catch {
    invalid("Invalid attachment upload");
  }
}

function attachmentMetadata(id: string, file: R2Object): SaleAttachment {
  const metadata = file.customMetadata!;
  return {
    id,
    name: metadata.name,
    size: file.size,
    content_type: metadata.content_type,
    added_at: metadata.added_at,
    added_by: metadata.added_by,
    added_by_name: metadata.added_by_name,
  };
}

export async function saleAttachmentRequest(
  request: Request,
  env: Env,
  auth: SaleAdmin,
  id?: string,
) {
  if (!id && request.method === "POST") {
    const data = await uploadBody(request);
    const file = data.get("file");
    if (
      !file ||
      typeof file === "string" ||
      !file.size ||
      file.size > saleAttachmentMaxBytes
    )
      invalid("Select a non-empty file, 10 MB or smaller");
    const name =
      Array.from(file.name.replace(/[\u0000-\u001f\u007f/\\]/g, "_").trim())
        .slice(0, 240)
        .join("") || "attachment";
    const attachmentId = newId("attachment");
    const addedBy = await sql(
      env.DB,
      "SELECT display_name FROM users WHERE id=?",
      auth.userId,
    ).first<string>("display_name");
    const saved = await env.SALE_ATTACHMENTS.put(
      keyFor(auth.businessId, attachmentId),
      file.stream(),
      {
        httpMetadata: { contentType: "application/octet-stream" },
        customMetadata: {
          name,
          content_type: file.type || "application/octet-stream",
          added_at: new Date().toISOString(),
          added_by: auth.userId,
          added_by_name: addedBy || auth.userId,
        },
      },
    );
    return respond(attachmentMetadata(attachmentId, saved!), 201);
  }
  if (id && request.method === "GET") {
    recordId(id, "attachment ID");
    const key = keyFor(auth.businessId, id);
    const file = await env.SALE_ATTACHMENTS.get(key);
    if (!file) missing("Attachment");
    if (file.customMetadata?.added_by !== auth.userId) {
      const attached = await sql(
        env.DB,
        `SELECT 1 FROM sales s, json_each(s.activity_json,'$.attachments') a
         WHERE s.business_id=? AND json_extract(a.value,'$.id')=? LIMIT 1`,
        auth.businessId,
        id,
      ).first();
      if (!attached) missing("Attachment");
    }
    const name = file.customMetadata?.name || "attachment";
    return new Response(file.body, {
      headers: {
        "content-type": "application/octet-stream",
        "content-disposition": `attachment; filename="attachment"; filename*=UTF-8''${encodeURIComponent(name).replace(/['()*]/g, (character) => "%" + character.charCodeAt(0).toString(16))}`,
        "content-length": String(file.size),
        "x-content-type-options": "nosniff",
        "cache-control": "private, no-store",
      },
    });
  }
  return respond({ error: "Method not allowed" }, 405);
}

export async function prepareSaleActivity(
  env: Env,
  context: PosContext,
  input: unknown,
  priorJson?: string | null,
) {
  const prior = readSaleActivity(priorJson);
  if (input === undefined) return JSON.stringify(prior);
  const body = object(input);
  if (
    Object.keys(body).some(
      (key) => !["attachment_ids", "comments"].includes(key),
    )
  )
    invalid("Unsupported sale activity field");
  const ids = list(body.attachment_ids, "attachments", saleAttachmentLimit).map(
    (id) => recordId(id, "attachment ID"),
  );
  if (new Set(ids).size !== ids.length) invalid("Duplicate attachment");
  const attachments = await Promise.all(
    ids.map(async (id) => {
      const file = await env.SALE_ATTACHMENTS.head(
        keyFor(context.identity.business_id, id),
      );
      if (
        !file ||
        (file.customMetadata?.added_by !== context.identity.user_id &&
          !prior.attachments.some((attachment) => attachment.id === id))
      )
        missing("Attachment");
      return attachmentMetadata(id, file);
    }),
  );
  const comments = [...prior.comments];
  const idsSeen = new Set<string>();
  for (const value of list(body.comments, "comments", saleCommentLimit)) {
    const comment = object(value);
    if (Object.keys(comment).some((key) => !["id", "text"].includes(key)))
      invalid("Unsupported comment field");
    const id = recordId(comment.id, "comment ID");
    const text = string(comment.text, "comment", saleCommentMaxLength);
    if (idsSeen.has(id)) invalid("Duplicate comment");
    idsSeen.add(id);
    const saved = comments.find((comment) => comment.id === id);
    if (saved) {
      if (saved.text !== text) invalid("Saved comments cannot be changed");
      continue;
    }
    comments.push({
      id,
      text,
      created_at: context.now,
      created_by: context.identity.user_id,
      created_by_name: context.identity.display_name,
    });
  }
  if (comments.length > saleCommentLimit)
    invalid("A sale can have at most 200 comments");
  return JSON.stringify({ attachments, comments });
}
