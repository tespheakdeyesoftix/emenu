import { workspaceBannerMaxBytes } from "../../../shared/workspaceHome";
import type { Env } from "./index";
import { conflict, invalid, respond, sql } from "./posApiCore";

const imageTypes = new Set(["image/jpeg", "image/png", "image/webp"]);
const objectKey = (userId: string, bannerId: string) =>
  `workspace-banners/${encodeURIComponent(userId)}/${encodeURIComponent(bannerId)}`;

export async function readPrivateImage(request: Request, maxBytes: number) {
  const contentType = request.headers.get("content-type") ?? "";
  if (!imageTypes.has(contentType)) invalid("Choose a JPG, PNG or WebP image.");
  if (Number(request.headers.get("content-length")) > maxBytes) return null;
  const reader = request.body?.getReader();
  if (!reader) invalid("Choose an image to upload.");
  const buffer = new Uint8Array(maxBytes);
  let size = 0;
  try {
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      if (size + value.length > buffer.length) {
        await reader.cancel();
        return null;
      }
      buffer.set(value, size);
      size += value.length;
    }
  } finally {
    reader.releaseLock();
  }
  const image = buffer.subarray(0, size);
  const prefix = String.fromCharCode(...image.subarray(0, 12));
  const valid = contentType === "image/webp"
    ? prefix.startsWith("RIFF") && prefix.slice(8) === "WEBP"
    : contentType === "image/png"
      ? prefix.startsWith("\x89PNG\r\n\x1a\n")
      : prefix.startsWith("\xff\xd8\xff");
  if (size < 12 || !valid) invalid("Choose a valid JPG, PNG or WebP image.");
  return { image, contentType };
}

const bannerIdSql = "json_extract(preferences_json, '$.mobileHomeBannerId')";

async function currentBannerId(db: D1Database, userId: string) {
  return sql(db, `SELECT ${bannerIdSql} AS id FROM users WHERE id=?`, userId).first<string>("id");
}

export async function workspaceBanner(request: Request, env: Env, userId: string) {
  const { DB: db, SALE_ATTACHMENTS: bucket } = env;
  const previous = await currentBannerId(db, userId);
  if (request.method === "GET") {
    const file = previous && await bucket.get(objectKey(userId, previous));
    if (!file) return new Response(null, { status: 204 });
    return new Response(file.body, {
      headers: {
        "content-type": file.httpMetadata?.contentType ?? "image/webp",
        "content-length": String(file.size),
      },
    });
  }

  if (request.method !== "PUT" && request.method !== "DELETE") {
    const response = respond({ error: "Method not allowed" }, 405);
    response.headers.set("allow", "GET, PUT, DELETE");
    return response;
  }

  let next: string | null = null;
  if (request.method === "PUT") {
    const upload = await readPrivateImage(request, workspaceBannerMaxBytes);
    if (!upload) return new Response(null, { status: 413 });
    const { image, contentType } = upload;
    next = crypto.randomUUID();
    await bucket.put(objectKey(userId, next), image, { httpMetadata: { contentType } });
  } else if (!previous) {
    return respond({ saved: true });
  }

  try {
    const update = next
      ? sql(db, `UPDATE users SET preferences_json=json_set(preferences_json, '$.mobileHomeBannerId', ?)
          WHERE id=? AND ${bannerIdSql} IS ? RETURNING id`, next, userId, previous)
      : sql(db, `UPDATE users SET preferences_json=json_remove(preferences_json, '$.mobileHomeBannerId')
          WHERE id=? AND ${bannerIdSql} IS ? RETURNING id`, userId, previous);
    if (!await update.first()) conflict("The banner changed. Reload Home and try again.");
  } catch (error) {
    // If the write outcome was uncertain, only remove an object that is confirmed unused.
    if (next) {
      const active = await currentBannerId(db, userId).catch(() => next);
      if (active !== next) await bucket.delete(objectKey(userId, next)).catch(() => {});
    }
    throw error;
  }
  if (previous) await bucket.delete(objectKey(userId, previous)).catch(() => {});
  return respond({ saved: true });
}
