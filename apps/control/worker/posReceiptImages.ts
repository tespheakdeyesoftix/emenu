import type { Env } from "./index";
import {
  choice,
  conflict,
  digest,
  invalid,
  missing,
  object,
  PosError,
  respond,
  sql,
} from "./posApiCore";

const imageFields = [
  ["logo_png", "logo_url", 192],
  ["bank_qr_png", "bank_qr_url", 512],
] as const;
export function receiptPng(bytes: Uint8Array, maxEdge: number) {
  if (bytes.length < 57 || bytes.length > 163840)
    invalid("Receipt image must be a PNG up to 160 KiB");
  const png = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  if (
    png.getUint32(0) !== 0x89504e47 ||
    png.getUint32(4) !== 0x0d0a1a0a ||
    png.getUint32(8) !== 13 ||
    png.getUint32(12) !== 0x49484452 ||
    png.getUint32(bytes.length - 8) !== 0x49454e44 ||
    [png.getUint32(16), png.getUint32(20)].some(
      (edge) => edge < 1 || edge > maxEdge,
    )
  )
    invalid(`Choose a PNG receipt image up to ${maxEdge} pixels per side`);
  return { width: png.getUint32(16), height: png.getUint32(20) };
}
export function receiptImagePng(
  value: unknown,
  maxEdge: number,
): string | null {
  if (value === null) return null;
  if (typeof value !== "string" || value.length > 218456)
    invalid("Receipt image exceeds 160 KiB");
  let bytes: Uint8Array;
  try {
    bytes = Uint8Array.from(atob(value), (character) =>
      character.charCodeAt(0),
    );
  } catch {
    invalid("Invalid receipt image encoding");
  }
  receiptPng(bytes, maxEdge);
  return value;
}
async function storeImage(
  env: Env,
  businessId: string,
  bytes: Uint8Array,
  maxEdge: number,
) {
  const dimensions = receiptPng(bytes, maxEdge),
    hash = await digest(
      businessId +
        ":" +
        [
          ...new Uint8Array(
            await crypto.subtle.digest("SHA-256", new Uint8Array(bytes)),
          ),
        ]
          .map((byte) => byte.toString(16).padStart(2, "0"))
          .join(""),
    );
  const id = "rimg_" + hash,
    key = businessId + "/receipt-images/" + hash + ".png";
  if (
    !(await sql(
      env.DB,
      "SELECT 1 FROM media WHERE id=? AND business_id=?",
      id,
      businessId,
    ).first())
  ) {
    await env.MEDIA.put(key, bytes, {
      httpMetadata: { contentType: "image/png" },
    });
    await sql(
      env.DB,
      "INSERT INTO media(id,business_id,object_key,filename,content_type,size_bytes) VALUES (?,?,?,'receipt-image.png','image/png',?) ON CONFLICT(id) DO NOTHING",
      id,
      businessId,
      key,
      bytes.length,
    ).run();
  }
  return { id, url: "/media/" + id, ...dimensions, bytes: bytes.length };
}
function imageId(value: unknown) {
  if (typeof value !== "string" || value.length > 2048)
    invalid("Use an uploaded receipt image URL");
  let url: URL;
  try {
    url = new URL(value, "https://receipt.invalid");
  } catch {
    invalid("Use an uploaded receipt image URL");
  }
  if (
    !["http:", "https:"].includes(url.protocol) ||
    url.search ||
    url.hash ||
    !/^\/media\/[a-zA-Z0-9_-]{1,80}$/.test(url.pathname)
  )
    invalid("Use an uploaded receipt image URL");
  return url.pathname.slice(7);
}
async function storedUrl(
  env: Env,
  businessId: string,
  value: unknown,
  maxEdge: number,
) {
  const id = imageId(value),
    media = await sql(
      env.DB,
      "SELECT object_key,size_bytes,content_type FROM media WHERE business_id=? AND id=?",
      businessId,
      id,
    ).first<{ object_key: string; size_bytes: number; content_type: string }>();
  if (!media || media.content_type !== "image/png" || media.size_bytes > 163840)
    invalid("Choose a PNG receipt image uploaded by this business");
  const image = await env.MEDIA.get(media.object_key);
  if (!image || image.size > 163840)
    invalid("Receipt image is unavailable. Upload it again.");
  receiptPng(new Uint8Array(await image.arrayBuffer()), maxEdge);
  return "/media/" + id;
}
export async function normalizeReceiptImages(
  env: Env,
  businessId: string,
  value: Record<string, unknown>,
): Promise<Record<string, unknown>> {
  const receipt = { ...value };
  for (const [legacy, url, maxEdge] of imageFields) {
    if (receipt[legacy] != null) {
      const png = receiptImagePng(receipt[legacy], maxEdge)!;
      receipt[url] = (
        await storeImage(
          env,
          businessId,
          Uint8Array.from(atob(png), (character) => character.charCodeAt(0)),
          maxEdge,
        )
      ).url;
    } else if (receipt[url] != null)
      receipt[url] = await storedUrl(env, businessId, receipt[url], maxEdge);
    delete receipt[legacy];
  }
  if (Array.isArray(receipt.variants))
    receipt.variants = await Promise.all(
      receipt.variants.map(async (value) => {
        const variant = object(value);
        if ("variants" in variant)
          invalid("Nested receipt templates are not supported");
        return normalizeReceiptImages(env, businessId, variant);
      }),
    );
  return receipt;
}
export function receiptImageUrls<T extends Record<string, unknown>>(
  value: T,
  origin: string,
): T {
  const result = { ...value } as Record<string, unknown>;
  for (const [, key] of imageFields)
    if (
      typeof result[key] === "string" &&
      /^\/media\/[a-zA-Z0-9_-]+$/.test(result[key] as string)
    )
      result[key] = origin + result[key];
  if (Array.isArray(result.variants))
    result.variants = result.variants.map((value) =>
      receiptImageUrls(object(value), origin),
    );
  return result as T;
}
export async function uploadReceiptImage(
  request: Request,
  env: Env,
  businessId: string,
) {
  const type = request.headers.get("content-type") ?? "";
  if (!type.toLowerCase().startsWith("multipart/form-data;"))
    throw new PosError(
      415,
      "UNSUPPORTED_MEDIA_TYPE",
      "Send multipart/form-data with kind and file",
    );
  const reader = request.body?.getReader();
  if (!reader) invalid("Choose a PNG receipt image");
  let size = 0;
  const chunks: Uint8Array[] = [];
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > 192 * 1024) {
      await reader.cancel();
      throw new PosError(
        413,
        "REQUEST_TOO_LARGE",
        "Receipt image upload exceeds 192 KiB",
      );
    }
    chunks.push(value);
  }
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const part of chunks) {
    bytes.set(part, offset);
    offset += part.byteLength;
  }
  let form: FormData;
  try {
    form = await new Response(bytes, {
      headers: { "content-type": type },
    }).formData();
  } catch {
    invalid("Invalid receipt image upload");
  }
  const kind = choice(form.get("kind"), "image kind", [
      "logo",
      "bank_qr",
    ] as const),
    file = form.get("file");
  if (!file || typeof file === "string" || file.type !== "image/png")
    invalid("Choose a PNG receipt image");
  const saved = await storeImage(
    env,
    businessId,
    new Uint8Array(await file.arrayBuffer()),
    kind === "logo" ? 192 : 512,
  );
  return respond(
    { ...saved, url: new URL(saved.url, request.url).href, kind },
    201,
  );
}
export async function migrateProfileReceiptImages(
  env: Env,
  businessId: string,
  profileId: string,
) {
  const row = await sql(
    env.DB,
    "SELECT config_json,pending_config_json FROM pos_profiles WHERE business_id=? AND id=?",
    businessId,
    profileId,
  ).first<{ config_json: string; pending_config_json: string | null }>();
  if (!row) missing("POS profile");
  const convert = async (value: string | null) => {
    if (value == null) return null;
    const config = JSON.parse(value);
    if (!config.pos_receipt) return value;
    config.pos_receipt = await normalizeReceiptImages(
      env,
      businessId,
      object(config.pos_receipt),
    );
    return JSON.stringify(config);
  };
  const active = await convert(row.config_json),
    pending = await convert(row.pending_config_json);
  if (active === row.config_json && pending === row.pending_config_json)
    return { profile_id: profileId, migrated: false };
  const result = await sql(
    env.DB,
    "UPDATE pos_profiles SET config_json=?,pending_config_json=?,version=version+1 WHERE business_id=? AND id=? AND config_json=? AND pending_config_json IS ?",
    active,
    pending,
    businessId,
    profileId,
    row.config_json,
    row.pending_config_json,
  ).run();
  if (!result.meta.changes)
    conflict("Profile changed. Refresh and retry receipt image migration.");
  return { profile_id: profileId, migrated: true };
}
