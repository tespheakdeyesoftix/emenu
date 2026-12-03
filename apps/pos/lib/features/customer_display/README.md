# Customer display

Owners configure this feature in **Settings → Customer display**. Enable it, add
promotion media, assign a static image to each bank QR payment method, then open
the display from the rail or drawer. Auto-launch is optional and disabled by
default. Without another screen, the launch action offers a local preview.

The four modes are welcome/promotions, current order, selected bank QR, and
confirmed payment. Thank-you screens last six seconds by default (five to seven
seconds in settings). Starting another order immediately replaces them. QR images
do not confirm a bank transaction: the cashier still completes the existing POS
payment flow. Video previews on the cashier screen use a placeholder; actual
video plays muted on the customer screen.

## Structure

- `CustomerDisplayBinding` installs the register-scoped GetX service/controller.
- `CustomerDisplayController` observes sale quote inputs, payment previews and
  committed checkout events, projects public snapshots, and controls screen state.
- `CustomerDisplayService` persists profile settings, uploads/downloads media,
  and coalesces native snapshot delivery. Downloads have bounded concurrency.
- `CustomerDisplaySettingsController` owns settings drafts, validation and saves.
- `CustomerDisplayView` and its focused private widgets render public content.
- `CustomerDisplayMedia` maintains a business/profile-scoped, bounded disk cache.
- `CustomerDisplayPlatform` is injectable for deterministic lifecycle tests.

Android uses `CustomerDisplayHost.kt`, Android Presentation and an independent
Flutter engine. Windows uses `customer_display.cpp`, a nonactivating borderless
window and its own Flutter view controller. Both start `customerDisplayMain`.
That entrypoint initializes playback and the public UI without opening register
storage, starting synchronization, or displaying cashier navigation. Standard
Android secondary-display support is required; mirrored screens and external
devices with a separate vendor-only communication protocol are not independent
Android displays.

The internal `emenu/customer_display` channel exposes `screens`, `open`, `close`,
`publish`, `stopMedia`, and `status` to the cashier engine. The public engine uses `ready` to
obtain the retained snapshot and receives `state` updates. Native hosts forward
`status` to that engine for render diagnostics. Disconnects close the surface;
reconnecting can auto-launch again. Manual close suppresses auto-launch for the
current session. Video decoders are released before normal screen shutdown.
Hardware screen selection is session-local.

## Profile and API

### Appearance and branding

Open **Settings → Customer display → Appearance & branding**. Garden, Midnight,
Ocean, Sunset, Royal and Minimal presets provide starting palettes. Every preset
can be customized with heading/body fonts and weights, overall text scale,
individual font sizes, line and letter spacing, colors, card borders/shadows,
padding, corners, column placement/width, QR dimensions, visibility, screen text,
custom logo/background images, image opacity/fit and transition durations.

The inline preview updates as controls change; full-screen preview covers all
four modes. Reset appearance restores styling while keeping promotion media and
bank QR assignments. Theme changes do not recolor the bank QR image or its white
quiet margin. Blank message overrides retain the existing language translations.
Fonts are bundled for offline use, including Noto Sans, Noto Sans Khmer,
Battambang, Arimo and Moul.

The default **Follow POS language** option updates the customer screen immediately
when the operator changes the POS language, including order names, portions and
modifiers. It also follows the device language restored at startup. An explicitly
selected English or Khmer display language stays fixed. Custom message overrides
are shown as entered; leave them blank to use the translated defaults.

Appearance lives in the optional `config.customer_display.appearance` object.
Older registers that omit this object cannot accidentally erase a saved theme;
new editors send explicit defaults when the owner resets it. Deploy the Worker
and POS updates together to enable appearance persistence.

Uploaded image content remains in Media/R2. Profile configuration stores only
media URLs and the image/video type, bank-to-QR URL mappings, and appearance
`logo_url` / `background_image_url` strings. Image bytes, base64 data and cached
filesystem paths never belong in profile configuration. Resolved cache paths are
sent only in local display/preview snapshots.

`scripts/generate-customer-display-appearance.mjs` is the source of truth for
appearance defaults, controls, bounds and presets. Run it to regenerate the
Flutter field definitions and TypeScript validator registry; `--check` detects
drift. Add controls there and consume their values in the renderer when extending
the feature. Client parsing and backend validation share the same definitions.

Deploy the Control Worker changes together with the rebuilt POS app. No database
migration is required. Settings live in `config.customer_display`, schema version
1, and travel through existing offline profile snapshots. Missing configuration
keeps the feature disabled. Active and pending configurations are updated
together; unrelated profile edits preserve the current display configuration.

Routes below are relative to `/api/integrations/pos/v1`:

- `GET /settings/customer-display` returns `{settings, version}`.
- `PUT /settings/customer-display` accepts `{settings, version}`. Owner-only;
  concurrent edits return `SETTINGS_CHANGED` and require reloading the editor.
- `POST /settings/customer-display/media` accepts multipart `file`, owner-only,
  and returns `{url, type, bytes}`. Files use existing Media/R2 storage.

Settings editing and uploads require connectivity. Previously downloaded media,
order updates, and locally committed payments remain usable offline. External
media is downloaded without POS credentials and must be a direct file URL, not a
webpage or streaming playlist. Failed files fall back to branded content.

Up to 10 promotion items: PNG/JPEG/WebP up to 8 MiB, or MP4 up to 50 MiB. Bank QR
images are limited to 2 MiB. Prefer H.264 MP4 for hardware compatibility. A video
mode loops the first configured video; single-image mode uses the first image;
slideshow mode cycles configured images. The disk cache is capped at 1 GiB,
preserving the current profile's downloaded assets during eviction.

## Verification

Run `flutter test test/customer_display_test.dart` for state transitions,
timing, screen lifecycle, cache behavior and compact/large layouts. The API
coverage is in `tests/pos-api.test.mjs` under the `customer display` test names.
Run `flutter test test/customer_display_appearance_test.dart` for all theme
presets and modes, compact and large layouts, extreme font sizes, live previews,
URL-only serialization and QR contrast. Run
`node scripts/generate-customer-display-appearance.mjs --check` from the repository
root to verify the shared appearance definitions are synchronized.
The same tests cover saving a theme to SQLite and restoring it in a fresh offline
register, plus live language-button changes in all four customer modes.

For Android, run `flutter test integration_test/customer_display_platform_test.dart
-d <device>`. For Windows with an extended monitor, run `flutter drive -d windows
--driver=test_driver/customer_display_driver.dart
--target=integration_test/customer_display_platform_test.dart`. Use drive on
Windows so the test target retains its named secondary-engine entrypoint.
These checks require an actual external monitor or an Android simulated secondary display.
It verifies the separate engine renders all four modes, reports no Flutter layout
errors, and reopens without replacing the cashier screen. Add
`--dart-define=CUSTOMER_DISPLAY_VIDEO_URL=<direct MP4 URL>` to also verify muted
video starts on the secondary engine. A physical SUNMI model
and Windows extended-screen setup should additionally verify video, hotplug,
mixed DPI, and cashier input focus before rollout.
