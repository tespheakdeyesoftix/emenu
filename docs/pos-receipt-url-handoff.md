# POS app prompt: receipt images stored on the server

Update the POS app to consume the new eMenu receipt image API. The backend and Admin Control are already updated locally. Do not deploy anything. Preserve existing receipt layout, thermal rendering, printer mappings, language options, copy counts, template variants, and offline printing.

## Backend contract

- Receipt settings now use `logo_url` and `bank_qr_url`, including in each `variants` entry. Settings no longer store or return `logo_png` or `bank_qr_png` after conversion.
- Upload first: `POST /api/integrations/pos/v1/settings/pos-receipt/images` with the active profile bearer token and multipart fields `kind=logo|bank_qr` and `file=<PNG bytes>`. Let the HTTP library generate the multipart boundary. Owner/manager access is required. Uploads on a read-only subscription are rejected.
- Resize/encode locally to PNG before upload: logo max 192×192 pixels; bank QR max 512×512; each file max 160 KiB. Total multipart body max 192 KiB. Preserve proportions and QR readability.
- A successful upload returns HTTP 201: `{id, url, width, height, bytes, kind}`. Store the returned URL in the edited template. Repeated identical images in the same business reuse the media ID. The server stores bytes in Cloudflare R2, with tenant ownership in the existing media table.
- Save metadata with `PUT /api/integrations/pos/v1/settings/pos-receipt`. Keep the current required receipt fields and `expected_variants_version` behavior. Submit URL fields only; omit unchanged fields, and send explicit null to remove an image. Do not send a non-null URL together with a legacy PNG field for that image.
- GET the same endpoint for `{pos_receipt: settingsOrNull}`. `GET /context` also includes the current settings at `profile.config.pos_receipt`. Returned URLs are absolute; persisted paths may be `/media/{id}`. Resolve relative paths against the selected API origin, never the POS web origin.
- Logo fallback remains `profile.config.receipt_logo_url` when no receipt-specific `logo_url` is set. `bank_qr_url` has no fallback. Existing physical print dimensions, image proportions and paid-versus-requested bill QR rules remain unchanged.
- Image URLs use the API `/media/{id}` endpoint and can be downloaded without a bearer token. The settings/upload endpoints still require authenticated profile access. Never put bearer tokens into image URLs or logs.
- `POST /api/integrations/pos/v1/settings/pos-receipt/migrate-images` idempotently converts embedded active/pending receipt settings and variants. Refresh context afterward because migration may increment the profile version. Existing `variants_version` values are preserved. Admins can also call `POST /api/admin/pos/profiles/{id}/receipt-images/migrate`.
- Legacy base64 PUT inputs are temporarily accepted and converted server-side, but all new POS writes must use uploaded URLs. Ordinary Admin profile APIs omit `pos_receipt` and preserve it internally; do not use those endpoints to edit receipt preferences.

## POS changes to implement

1. Update receipt settings models, JSON parsing, serialization, template cloning and variant editing to use URL fields. Remove embedded PNGs from persisted settings, profile caches and outgoing receipt-setting JSON. Preserve other preferences and unknown compatible fields.
2. Add the multipart upload service using the active profile session. On image selection, resize/encode, upload, then put the returned URL into that specific draft/variant. Show progress/errors; disable Save until uploads finish. A failed upload must retain the previous saved image and must not clear its URL. Removing an image sends null explicitly.
3. Keep downloaded image bytes in a separate local asset cache for preview, ESC/POS rasterization and offline printing. Cache by API origin + business ID + media ID/URL. Deduplicate shared images across templates. Prefetch/cache settings images after loading context and after upload/save. Include the business-logo fallback in the same cache. Do not re-embed cached bytes in settings JSON.
4. Update renderers to obtain PNG bytes from that cache. Preserve logo/QR size limits, aspect ratio, white background handling and current raster rendering. Keep preview/print asynchronous loading predictable; show an actionable image-download failure instead of crashing or silently corrupting a receipt. Offline printing must continue using cached bytes.
5. Handle old local settings that still contain embedded images: keep usable cached bytes, upload/convert when online, then save URLs. Do not discard unsaved local edits by blindly reloading context. Queue/retry failed image transfers; never silently persist an invalid `data:` URL. A migration or save 409 should trigger refresh/reconciliation without losing the draft.
6. Test logo and bank QR upload/removal, fallback logo, multiple variants sharing one image, reload, API switching, tenant/cache isolation, unavailable image URLs, upload failures, offline printing and stale variant conflicts. Preserve existing receipt output behavior and run the relevant POS tests.

Suggested starting points (inspect before editing): `apps/pos/lib/features/settings/widgets/pos_receipt_setting.dart`, `apps/pos/lib/features/printing/receipt_assets.dart`, `apps/pos/lib/features/printing/receipt_data.dart`, `apps/pos/lib/features/printing/receipt_renderer.dart`, receipt template/model/service code, and receipt settings/printing tests.

Report exactly which POS files changed, the checks run, and any remaining compatibility limits. Do not modify Admin Control, the API, live services or unrelated POS work in this follow-up.
