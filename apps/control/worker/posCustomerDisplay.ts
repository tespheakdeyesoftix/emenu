import type { CustomerDisplaySettings } from '../../../shared/customerDisplay';
import { customerDisplayAppearanceFields } from '../../../shared/customerDisplayAppearance';
import type { Env } from './index';
import { bodyOf, boolean, choice, integer, invalid, object, PosError, respond, sql, string, type PosContext } from './posApiCore';

const imageTypes = new Set(['image/png', 'image/jpeg', 'image/webp']);
const imageLimit = 8 * 1024 * 1024;
const videoLimit = 50 * 1024 * 1024;

export function readCustomerDisplaySettings(value: unknown): CustomerDisplaySettings {
  const input = object(value);
  if ((input.schema_version ?? 1) !== 1) invalid('Unsupported customer display settings version');
  if (!Array.isArray(input.media ?? []) || ((input.media ?? []) as unknown[]).length > 10) invalid('Choose up to 10 promotion items');
  const bankQr = object(input.bank_qr ?? {});
  if (Object.keys(bankQr).length > 60) invalid('Too many bank QR images');
  return {
    schema_version: 1,
    ...(input.appearance === undefined ? {} : {appearance:readCustomerDisplayAppearance(input.appearance)}),
    enabled: boolean(input.enabled ?? false, 'enabled'),
    auto_launch: boolean(input.auto_launch ?? false, 'auto_launch'),
    promotion_mode: choice(input.promotion_mode ?? 'image', 'promotion_mode', ['image', 'slideshow', 'video'] as const),
    image_fit: choice(input.image_fit ?? 'cover', 'image_fit', ['cover', 'contain'] as const),
    layout: choice(input.layout ?? 'automatic', 'layout', ['automatic', 'orders_only'] as const),
    language: choice(input.language ?? 'follow_pos', 'language', ['follow_pos', 'en', 'km'] as const),
    slide_seconds: integer(input.slide_seconds ?? 8, 'slide_seconds', 3, 60),
    success_seconds: integer(input.success_seconds ?? 6, 'success_seconds', 5, 7),
    media: ((input.media ?? []) as unknown[]).map(item => {
      const media = object(item);
      return { url: mediaUrl(media.url), type: choice(media.type, 'media type', ['image', 'video'] as const) };
    }),
    bank_qr: Object.fromEntries(Object.entries(bankQr).map(([id, url]) => {
      if (!/^[a-zA-Z0-9_-]{1,80}$/.test(id)) invalid('Invalid QR payment type');
      return [id, mediaUrl(url)];
    })),
  };
}

export function readCustomerDisplayAppearance(value: unknown): Record<string,string|number|boolean> {
  const input=object(value),result:Record<string,string|number|boolean>={};
  for(const [key,field] of Object.entries(customerDisplayAppearanceFields)) {
    const candidate=input[key]??field.value;
    switch(field.kind) {
      case 'boolean': result[key]=boolean(candidate,key);break;
      case 'number':
        if(typeof candidate!=='number'||!Number.isFinite(candidate)||candidate<field.min!||candidate>field.max!) invalid(`Invalid ${field.label}`);
        result[key]=candidate;break;
      case 'color':
        if(typeof candidate!=='string'||!/^#[0-9a-fA-F]{6}$/.test(candidate)) invalid(`Invalid ${field.label}`);
        result[key]=candidate.toUpperCase();break;
      case 'choice':
        if(typeof candidate!=='string'||!Object.hasOwn(field.choices!,candidate)) invalid(`Invalid ${field.label}`);
        result[key]=candidate;break;
      case 'url': result[key]=candidate===''?'':mediaUrl(candidate);break;
      case 'text':
        if(typeof candidate!=='string'||candidate.length>field.maxLength!) invalid(`Invalid ${field.label}`);
        result[key]=candidate.trim();break;
    }
  }
  return result;
}

function mediaUrl(value: unknown): string {
  const text = string(value, 'media URL', 2048);
  if (/^\/media\/[a-zA-Z0-9_-]{1,80}$/.test(text)) return text;
  let url: URL;
  try { url = new URL(text); } catch { invalid('Enter an HTTP or HTTPS media URL'); }
  if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password || !url.hostname) invalid('Enter an HTTP or HTTPS media URL');
  return url.toString();
}

async function normalizeSettings(env: Env, context: PosContext, value: CustomerDisplaySettings, origin: string) {
  async function asset(url: string, video: boolean, qr = false) {
    const parsed = new URL(url, origin);
    // Same-origin media references must belong to this business. External URLs
    // are downloaded by the POS without forwarding its session credentials.
    if (parsed.origin !== origin || !parsed.pathname.startsWith('/media/')) return url;
    const id = parsed.pathname.slice(7);
    if (!/^[a-zA-Z0-9_-]{1,80}$/.test(id) || parsed.search || parsed.hash) invalid('Invalid uploaded media reference');
    const stored = await sql(env.DB, 'SELECT content_type,size_bytes FROM media WHERE id=? AND business_id=?', id, context.identity.business_id)
      .first<{ content_type: string; size_bytes: number }>();
    if (!stored || !(video ? stored.content_type === 'video/mp4' : imageTypes.has(stored.content_type)) ||
        stored.size_bytes > (qr ? 2 * 1024 * 1024 : video ? videoLimit : imageLimit)) invalid('Choose a supported media file uploaded by this business');
    return '/media/' + id;
  }
  const available = new Set(context.config.payment_types.map(type => type.id));
  const banks = Object.keys(value.bank_qr);
  if (banks.length) {
    const result = await sql(env.DB, "SELECT id FROM pos_payment_types WHERE business_id=? AND kind='qr'", context.identity.business_id).all<{id: string}>();
    const qrTypes = new Set(result.results.map(type => type.id));
    for (const bank of banks) if (!available.has(bank) || !qrTypes.has(bank)) invalid('Choose a QR payment method from this POS profile');
  }
  return { ...value,
    ...(value.appearance ? {appearance: {...value.appearance,
      logo_url: value.appearance.logo_url ? await asset(value.appearance.logo_url as string,false) : '',
      background_image_url: value.appearance.background_image_url ? await asset(value.appearance.background_image_url as string,false) : '',
    }} : {}),
    media: await Promise.all(value.media.map(async item => ({...item, url: await asset(item.url, item.type === 'video')}))),
    bank_qr: Object.fromEntries(await Promise.all(Object.entries(value.bank_qr).map(async ([bank, url]) => [bank, await asset(url, false, true)]))),
  };
}

export function validateCustomerDisplayUpload(mime: string, size: number, prefix: Uint8Array) {
  const ascii = (start: number, count: number) => String.fromCharCode(...prefix.slice(start, start + count));
  const valid = prefix.length >= 12 && (
    mime === 'image/png' && prefix[0] === 137 && ascii(1, 3) === 'PNG' ||
    mime === 'image/jpeg' && prefix[0] === 255 && prefix[1] === 216 && prefix[2] === 255 ||
    mime === 'image/webp' && ascii(0, 4) === 'RIFF' && ascii(8, 4) === 'WEBP' ||
    mime === 'video/mp4' && ascii(4, 4) === 'ftyp'
  );
  if (!valid || size < 12 || size > (mime === 'video/mp4' ? videoLimit : imageLimit)) invalid('Upload PNG, JPG, WebP up to 8 MiB or MP4 up to 50 MiB');
}

export async function customerDisplaySettings(request: Request, env: Env, context: PosContext, readOnly: boolean) {
  if (request.method === 'GET') return respond({ settings: JSON.parse(context.profile.config_json).customer_display ?? readCustomerDisplaySettings({}), version: context.profile.version });
  if (request.method !== 'PUT') return new Response(null, {status: 405, headers: {Allow: 'GET, PUT'}});
  requireOwner(context, readOnly);
  const body = await bodyOf(request, 256 * 1024);
  const version = integer(body.version, 'version', 0);
  const incoming=object(body.settings);
  const previous=JSON.parse(context.profile.config_json).customer_display?.appearance;
  const proposed=readCustomerDisplaySettings(body.settings);
  // Older registers omit appearance. New editors send an explicit object,
  // including an empty/default object when the owner resets the theme.
  if(incoming.appearance===undefined&&previous) proposed.appearance=readCustomerDisplayAppearance(previous);
  const settings = await normalizeSettings(env, context, proposed, new URL(request.url).origin);
  const saved = await sql(env.DB, `UPDATE pos_profiles SET
    config_json=json_set(config_json,'$.customer_display',json(?1)),
    pending_config_json=CASE WHEN pending_config_json IS NULL THEN NULL ELSE json_set(pending_config_json,'$.customer_display',json(?1)) END,
    version=version+1 WHERE business_id=?2 AND id=?3 AND is_active=1 AND version=?4 RETURNING version`,
    JSON.stringify(settings), context.identity.business_id, context.profile.id, version).first<{version: number}>();
  if (!saved) throw new PosError(409, 'SETTINGS_CHANGED', 'Settings changed. Reload the customer display settings and try again.');
  return respond({ settings, version: saved.version });
}

function requireOwner(context: PosContext, readOnly: boolean) {
  if (context.identity.role !== 'owner') throw new PosError(403, 'OWNER_REQUIRED', 'Only the owner may change customer display settings');
  if (readOnly) throw new PosError(402, 'READ_ONLY', 'The profile is read only');
}

export async function uploadCustomerDisplayMedia(request: Request, env: Env, context: PosContext, readOnly: boolean) {
  if (request.method !== 'POST') return new Response(null, {status: 405});
  requireOwner(context, readOnly);
  const length = Number(request.headers.get('content-length') ?? 0);
  if (length > videoLimit + 65536) invalid('Media exceeds 50 MiB');
  let form: FormData;
  try { form = await request.formData(); } catch { invalid('Upload media as multipart/form-data'); }
  const file = form.get('file');
  if (!(file instanceof File)) invalid('Choose a media file');
  const prefix = new Uint8Array(await file.slice(0, 32).arrayBuffer());
  validateCustomerDisplayUpload(file.type, file.size, prefix);
  const id = 'cdm_' + crypto.randomUUID().replaceAll('-', '');
  const key = `${context.identity.business_id}/customer-display/${id}`;
  await env.MEDIA.put(key, file.stream(), {httpMetadata: {contentType: file.type}});
  try {
    await sql(env.DB, 'INSERT INTO media(id,business_id,object_key,filename,content_type,size_bytes) VALUES(?,?,?,?,?,?)',
      id, context.identity.business_id, key, file.name.slice(0, 200), file.type, file.size).run();
  } catch (error) { await env.MEDIA.delete(key); throw error; }
  return respond({url: '/media/' + id, type: file.type.startsWith('video/') ? 'video' : 'image', bytes: file.size}, 201);
}
