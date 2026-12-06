# ePOS

Flutter register for ePOS API v1. Khmer is the default language. Use the language button to switch to English.

Run `emenu_pos.exe` from its Windows release folder with the bundled DLLs and `data` directory. Close the previous POS window before opening an updated build.

If MSBuild reports `MSB3027` or `MSB3021` for `WebView2Loader.dll`, check the process named in the error. An ePOS instance running from `build/windows/x64/runner/Release` locks that folder. Close it normally when the register can go offline, then rerun the build. To keep the server available during future builds, copy the entire release folder to a separate deployment directory and run the server from that copy.

Changes to `windows/runner` (including cash drawer support) require a full Windows rebuild and app restart; Flutter hot reload and hot restart do not update the native executable. If printing reports `Unsupported print operation` after a drawer update, stop the running app and run `flutter run -d windows --dart-define-from-file=config/production.json` again, or rebuild and launch the complete release folder with `flutter build windows --release --dart-define-from-file=config/production.json`.

## Windows setup package

Run `powershell -ExecutionPolicy Bypass -File tool/build_windows_setup.ps1` from
this directory. It builds the production Windows release and creates
`build/windows/installer/ePOS-Setup-<version>-x64.exe`, a SHA-256 file, and a JSON
bundle manifest. Use `-SkipBuild` only to package an already-built release, or
pass `-BuildName 0.1.1 -BuildNumber 2` to set the app and setup version together.

The build downloads portable NSIS and the official Microsoft x64 Visual C++ and
WebView2 Evergreen standalone installers into the ignored `.tools` directory.
Microsoft signatures are verified before packaging. The full runtime installers
are embedded, so installation needs no internet. Activation and cloud features
still need their normal network connection. Use `-RefreshPrerequisites` to refresh
cached runtime downloads. WebView2's recorded installer version is the updater
version; setup detects the installed browser runtime separately.

On the destination PC, close ePOS, run setup, approve the administrator prompt,
and restart if requested. Open ePOS from its new desktop/Start menu shortcut using
the usual Windows account. Setup installs into Program Files by default, blocks
installation while the POS window is open, and never force-closes the register.
It retains AppData databases, credentials, PINs and device configuration. Uninstall
removes only packaged application files and shortcuts, retaining local register
data and shared Microsoft runtimes. Printer and graphics drivers remain specific
to the target hardware.

The build runs a non-installing runtime detection smoke check. Test the resulting
setup on a clean Windows 10/11 x64 PC before rolling it out to active registers.
The generated setup is unsigned; use your publishing certificate for signed
distribution.

## In-app update checks

On Android, **Settings → Check for update** compares the installed version and
build with the latest release. **Download update** opens the public download
URL in the device's browser.

Publish a JSON record under `pos:app-release:v1:android` in the Worker's
existing `CATALOG_CACHE` KV namespace. An absent key means no Android release
has been published. The deployed POS API Worker must serve
`GET /api/integrations/pos/v1/app-release?platform=android` without a POS session.
Verify this URL on the register's API origin. A successful response is HTTP 200
with `platform` and `release` fields. HTTP 401 means the active Worker has
routed the public update check to POS authentication.

```json
{
  "version": "0.1.4",
  "build_number": 2005,
  "download_url": "https://downloads.example.com/epos/epos-0.1.4.apk",
  "published_on": "2026-12-05",
  "release_notes": "Improved table plan and register updates."
}
```

Use the final APK's manifest values for `version` (`versionName`) and
`build_number` (`versionCode`). Inspect them with `aapt dump badging` before
publishing. Flutter split APKs include an ABI-specific offset. For example, an
arm64 release built from `0.1.4+5` can have `versionCode` 2005. A single APK
intended for multiple architectures should include their native libraries and
use a version code higher than every version it replaces. Use the same
application ID and signing key as the installed APK.
`download_url` is the public HTTPS link to the signed APK or store listing.
`published_on` (`YYYY-MM-DD`) and `release_notes` (up to 2,000 characters) are
optional. After publishing the Android app, save its metadata
in the Cloudflare dashboard or run this from the POS directory with your release
JSON file.

```powershell
npx wrangler kv key put pos:app-release:v1:android --binding CATALOG_CACHE --path .\release.json --config ..\control\wrangler.toml --remote
```

## Local setup

1. Start the eMenu API from the repository root with `npm run db:migrate:local` and `npm run dev:api`.
2. Configure a POS profile, payment types, and a catalog on the local API. Use a business owner for the first register setup. Follow the [POS API guide](../../docs/pos-api.md).
3. In this directory, run `flutter pub get` and `flutter run -d windows`. Windows builds need permission to create plugin links and the Desktop development with C++ workload. Standalone Visual Studio Build Tools 2022 works with MSVC, CMake, the Windows SDK, and C++ ATL (x86 and x64) for the secure storage plugin.
4. Activate the register with the business owner's registered email or phone number and password. If the account owns several active businesses, select the business to use. Select the POS profile. The first sign-in offers a six-digit PIN. Select **Skip** to continue with password sign-in. An owner or manager can open **Staff usernames** to set a username for a staff member who has profile access. Staff use their username or eMenu email and password. Use **Profile** at the bottom of the desktop rail to set or change a local PIN.

### SaaS deployment URLs

`POS_API_ORIGIN` sets the API origin for new activations. After authenticating the owner, the API returns the business slug. The POS saves it in the local register database when enrollment succeeds. `POS_ADMIN_URL` sets the web address opened by **Settings → Admin Control**. `POS_REGISTER_URL` sets the registration page opened in the device browser from sign-in. For local development use `http://localhost:5175/#register` and start the website with `npm run dev:site` from the repository root. The following PowerShell commands use the endpoints in the [production deployment guide](../../docs/production-deployment.md).

```powershell
$posUrls = @('--dart-define-from-file=config/production.json')
flutter run -d emulator-5554 @posUrls
flutter run -d windows @posUrls
flutter build windows --release @posUrls
flutter build apk --release @posUrls
flutter build appbundle --release @posUrls
```

Use [config/production.json](config/production.json) for Android runs and production
builds. It records the preferred deployment addresses: API
`https://pos-api.aagj7.com`, Admin Control `https://pos-admin.aagj7.com`, and public
registration site `https://epos.aagj7.com`. Replace `emulator-5554` with the device
ID from `flutter devices` when using another emulator or a physical phone.
These compile-time settings take effect after rebuilding; an already activated
register continues using its saved API address.

The register uses Drift with SQLite and stores its database in the app support directory. Operator PIN verifiers and POS session tokens use the OS credential store. The sales screen uses the cached profile catalog when the internet is unavailable.

### Sign in to the right local business

An activated register keeps its saved API address and displays its business slug at sign-in. An account from another business cannot sign in to that register, even with the correct password.

For local development, use `POS_DATA_PROFILE` to select a separate register database in a named subfolder of the app support directory. This keeps the default register's saved data available. For the existing bakery register, run:

```powershell
flutter run -d windows --debug --dart-define=POS_DATA_PROFILE=pheakdey-backery-local
```

Check that the sign-in screen shows `pheakdey-backery` and the same API used by Super Control. An activated bakery register connected to a local loopback API opens the password form with the demo cashier prefilled in debug builds. Enter the owner's credentials when testing owner tasks. In Super Control, generating or copying a temporary password does not save it: click **Reset credentials** and wait for **Account credentials reset** before using it. After signing in, select the profile and choose whether to set a six-digit PIN.

Profile names accept up to 64 letters, digits, hyphens, or underscores and must start with a letter or digit. A new name starts register setup; omitting `POS_DATA_PROFILE` uses the default register database.

## Table service

**Sell** opens the sale screen in disabled and optional table modes. In optional mode, staff can assign a table, return the bill to the counter, or open the table plan from the Sell toolbar. In required mode, **Sell** opens the table plan with the groups configured in Control. Tap a table to open a sale or resume its saved order.

**General Info** on the POS profile controls the table colors and the guest count keypad. **Save order**, **Hold bill**, and **Request bill** set the table state on the store register. To mark a table booked, assign it to a confirmed booking in Control.

## Pair tills on the store network

1. Connect both devices to the same store Wi-Fi/Ethernet network and keep internet available for activation and owner verification. Install the updated POS app on both devices.
2. Choose one main register per branch. Sign in as the owner while online, close any open working day, shifts and bills, and sync queued sales. Open **Settings → Offline POS server → Set up offline server**. This starts the local service and assigns the branch to this register. Other devices should pair with it. To invite a client, select the main register's store Wi-Fi/Ethernet IPv4 address and tap **New pairing code**. The one-use QR code lasts five minutes.
3. On a fresh second device, tap **Pair with main POS** on the login screen. On an already activated device, use **Settings → Client device** in the same business and branch. Tap **Find nearby servers** to select a running offline server on the same network. Enter a till name and request approval on the main register, or scan or paste its pairing code. On a fresh device, check the business name and ID, enter a till name and the owner's credentials, then tap **Pair this till**. The app uses the main register's branch and profile after verifying them. Generate a fresh QR if the invitation expires. Pair before recording local bills or sales.
4. On Windows, focus the pairing-code field and use a 2D USB QR scanner, or use **Copy code** on the main register and paste it on the second device. Windows camera scanning is not supported by the current scanner plugin. Android camera permission failures also offer manual entry. Use a fresh code for each device; used, replaced or expired codes are hidden and cannot pair another till.
5. Enroll each staff member on the tills they use with their account password and a local PIN. For an order-only phone, the owner can select **Settings → Device mode → Mobile order mode**. Pairing and device mode are separate settings.

To pair through Windows approval, select the discovered server, enter a till name and tap **Request pairing**. On Windows, sign in as the Owner and open **Settings → Offline POS server**. Compare the verification numbers on both devices. When they match, click **Allow** beside the correct till on Windows, then **Numbers match** on the requesting device. On a fresh device, finish the Owner sign-in. Requests expire after three minutes. Both devices need the approval update. Older servers support QR or pasted invitations.

Pairing verifies the main register using the TLS certificate fingerprint in the QR and checks the owner's business and branch. Discovery broadcasts a local address hint and never sends the pairing secret or owner credentials. It can correct the QR's address only for a matching certificate. QR and paste still work when discovery is unavailable. Keep the main register app running. Windows private-network firewalls need incoming TCP port 8879 for pairing and UDP port 8879 for discovery. Check the selected address, firewall, or Wi-Fi client isolation if clients cannot connect. Open **Offline POS server** on the main register to view paired tills or revoke access. Open **Client device** on a paired till to see its connection status.

To move the offline server, open **Settings → Offline POS server → Reset offline server** on the original main register and confirm. Reset releases the branch and stops that register's local server only when its drafts, bills, open shifts and working day are finished and all operations are synced. Then use **Set up offline server** on the replacement. A reset on a different device can clear its unused host setup but cannot release another device's branch. If the original device is unavailable, recover its register data and enrolled identity before releasing the assignment.

If the main POS reports **Use the designated store register** when opening a shift, hosting and branch ownership may be out of sync. Shift operations reload persisted local ownership first. A host can restore an unused assignment only when the server confirms this device owns it and no operation history would be lost. An assignment belonging to another device must be released from that device; missing operation history requires the original register data. A rejected enable attempt leaves setup retryable instead of stuck pending.

During an internet outage, tills on the same profile share shifts and held bills and can settle sales and post cash movements. Profiles that use working days share the branch day. An owner or manager can close it after all linked shifts and bills are resolved. Each profile has its own drawer totals, and a held bill can carry to the next shift on that profile.

After an interrupted response, the till retries the same command. The store register uploads operations in order when internet access returns. A rejected upload appears under **Shift** with its error and a **Retry** button. Fix the reported access or data issue, then retry. To move the branch, use **Reset offline server** on the main register while online once everything is closed and synced.

If an operator loses access before a saved entry uploads, the owner can select **Approve sync** under **Shift** on the designated register. Review the entry and enter a reason. The register saves the approval locally and retries it in order. The entry keeps its original operator. Recovery requires migration `0067_pos_store_recovery.sql` and a Worker that advertises `store_recovery`.

### Android emulator with the local Windows API

Use the same API service on both apps. An activated Windows register keeps its saved API address, even after rebuilding. If it uses `http://127.0.0.1:8787`, build the fresh Android client with `--dart-define=POS_API_ORIGIN=http://127.0.0.1:8787` and forward the emulator's loopback port to Windows:

```powershell
adb -s emulator-5554 reverse tcp:8787 tcp:8787
```

If reverse reports success but API requests still fail, the following emulator-only relay is an alternative. `10.0.2.2` is the Android emulator's alias for the Windows host loopback address. Keep the local API running on Windows port 8787. The relay must be started again after restarting the emulator; app restarts do not require restarting it. Use this only for local development, not physical Android devices.

```powershell
adb -s emulator-5554 reverse --remove tcp:8787
adb -s emulator-5554 shell 'nohup toybox nc -s 127.0.0.1 -p 8787 -L toybox nc 10.0.2.2 8787 > /data/local/tmp/pos-api-proxy.log 2>&1 < /dev/null &'
```

On the Android emulator, **Find nearby servers** searches the LAN and also queries the Windows host at `10.0.2.2:8879`. Select the business in the results, enter a till name and tap **Request pairing**, or scan or paste a fresh pairing code from Windows. A QR invitation expires after five minutes and can be used once. If the list is empty, check that Windows ePOS is running as the branch’s offline server and retry. Discovery uses UDP port 8879, separate from the development API relay.

If server setup reports **Close and sync existing activity first**, check unfinished current and table carts as well as held bills, open shifts, the working day, and pending sync entries. Finish them normally. Back up the register before any approved manual recovery; do not clear completed sales or reset the branch assignment to bypass the check.

If Android shows **Hold the current bill first** during pairing, return to Sell and check the current cart and any parked table orders. Selecting a table can leave an empty current cart. Keep orders that are still needed and pair a fresh till instead. If the drafts are disposable, clear them on the till, return to **Settings → Client device**, and request approval again. Holding an order locally also blocks enrollment.

## Sales and synchronization

The Notifications panel includes **Recent Activities** for the current business
and profile. It keeps up to 50 records in a device-local JSON file (separate from
the offline sales database) for created/updated orders, successfully printed
request bills, and paid/closed bills. Select a record to open its sale details.

On small screens (under 800 logical pixels), opening an existing POS bill shows its full-screen cart directly above the current screen. From the table plan, selecting an empty table or tapping **+** on a bill opens the sell screen as a full-screen page above the table plan. **Back** returns to the table plan, with the existing save/discard prompt for new items. Finishing the table order closes the stacked sell page. Wider screens retain the catalog and cart side by side.

On a large table screen, open the app bar **⋮ → Table plan management** menu to arrange tables per group. The entry requires the API's `table_layout_config` capability and at least 800 logical pixels of content width. Editing and saving require an online API connection, including on paired tills. Choose a group, drag tables, resize with the corner handles, choose a shape, and click **Save**. **Reset layout** is confirmed and takes effect only when saved. Closing or changing groups prompts to save, discard, or cancel.

Saved plans share the existing table statuses and bill actions. Small screens retain the grid. Desktop plans scroll when fitting would make labels too small; **All tables** also makes overlapping placements accessible. Unplaced active tables remain in a tray. Layouts are shared by group across profiles/devices. Conflicts preserve the draft and require reload or explicit reconciliation. A lost response freezes edits until the operator retries the same save or explicitly discards it; layouts never enter the sales outbox. The last fetched layout remains available in memory for read-only viewing while offline.

Use **Appearance** in the layout editor to choose plain, wood, floor tiles, brick wall, concrete, terrazzo, or garden backgrounds. Choose a color swatch or enter `#RRGGBB`, then apply it to the selected table or all placed tables in the group. An empty color restores the configured default. Custom fills apply to vacant tables; active tables keep live status colors. Click **Save** to persist appearance with the shared layout. Backgrounds are drawn locally and need no image downloads. Remote installations need the updated layout API Worker; no additional database migration is required.

**Appearance → Upload your floor plan** accepts PNG, JPG, and static WebP up to 8 MiB and 4096 pixels per side. PNG is recommended for sharp plan lines. The dialog suggests export dimensions matching the current canvas. Images are optimized to PNG, at most 2400 pixels per side and 2 MiB, and displayed proportionally without cropping. Upload previews in the draft; **Save** shares its image reference with other authorized tills. Replace by uploading again, or remove the image/select a preset and Save. Failed uploads preserve the previous background. Uploaded plans are encrypted in server storage and retrieved through the profile-bound API. The last eight loaded images are cached in memory; loading after restarting a till requires connectivity. The updated API Worker is required, with no additional database migration.

Table plan checks: `flutter test test/table_plan_model_test.dart test/table_plan_controller_test.dart test/table_plan_service_test.dart test/table_plan_image_test.dart test/table_plan_widget_test.dart`. The widget suite includes the actual app bar entry, mouse/touch dragging, responsive fallback, dirty navigation, reset, appearance, uploads, and previews in `build/table-plan-preview/`.

Open the working day and cashier shift when the profile requires them. Enter the opening cash by currency. Select products and a table when required. Hold a bill to resume it from Sales, or enter the payment entries to complete the sale. The register saves the sale and its sync job together. Sales shows whether each local sale is pending, synced, or needs review, and opens its saved receipt. On registers using the live API workflow, sync the shift’s sales before entering the final counts and closing it.

The current cart saves automatically on the till for the signed-in operator. Unlock the same till to resume it after a restart. Use **Hold** to share the bill with other tills. If another till edited the held bill, use **Discard draft** in the cart and reopen the latest bill from **Sales**. Discarding the local draft keeps the shared bill available.

Configure the device under **More → Receipt printer**. The selection is saved locally. Windows graphics printing uses the driver's DPI and printable area; configure its roll to match the template's `paper_mm`. For an ESC/POS printer, enable the thermal option and enter its native DPI, printable width in dots, and left inset. Receipts are rasterized once at that resolution using the bundled Noto Sans Khmer variable font and regular/bold Battambang faces, with Arial-compatible Arimo for Latin text and Noto Sans Symbols 2 for symbols. ESC/POS sends graphics bands, not text code pages.

On a SUNMI T2, open **Printer settings → Assign printer → Refresh** and select
**SUNMI Built-in Printer** for the receipt-printer destination. Android uses the
official SUNMI printer service (`com.sunmi:printerlibrary:1.0.24`); pairing or a LAN
scan is unnecessary for this internal printer. The app detects the configured
58/80 mm paper width, submits raster receipts through ESC/POS, and waits for the
transaction result. Paper, cover, cutter, and service failures are reported. A
timeout does not retry printing automatically; check the paper before reprinting.
Rebuild and install the Android APK after adding this native support. Verify a
receipt sample on the physical terminal before using it for bills.

**Request Bill**, **Save & Request Bill**, table-wide requests, and **Pay & Print** print only after their action succeeds. The cached `profile.config.receipt_designs.templates` compiled JSON layout supplies the receipt; YAML is not interpreted by the POS. With one enabled POS receipt, automatic printing requires `is_default`; with multiple enabled receipts, staff choose one before the batch prints. Cancelling that selection skips printing and keeps the saved sale. Request Bill uses `request_bill_copies` and payment uses `close_sale_copies`, falling back to `print_copies`, then 1. Valid counts are 1–10. The application owns copies; the driver always receives a copy count of 1. **Pay without print** remains available.

Use **More → Reprint requested bill** for a requested invoice. Open a paid bill in **Sales** and select its receipt action to reprint deliberately. Jobs use the completed sale snapshot, including recorded exchange rate, tax, discount and payments. Printer failure does not undo the sale or cause an automatic retry; check the printer before reprinting. Paid print jobs are audited after Windows accepts them. Rebuilds and synchronization do not print. Upgrade both store register and tills together so Request Bill responses include the completed print snapshots.

The print logo uses `config.assets.print_logo_url`, falling back to `config.receipt_designs.business.logo_url`, and is cached in the app support directory for offline use. Printer settings, cached logos, and Microsoft Print to PDF output are in that directory's `receipt-printing` folder. Microsoft Print to PDF saves there without a filename prompt; its driver may retain A4 paper while the receipt column keeps the template's physical width.

Receipt checks: `flutter test test/receipt_printing_test.dart test/receipt_action_flow_test.dart test/receipt_html_layout_test.dart` covers template selection, event copies, failed payment, snapshots, conditions, currency/date formats, font sizes, and raster bands. `flutter test -d windows integration_test/receipt_pdf_test.dart` runs Request Bill and Close Sale against an isolated in-memory register and the installed Microsoft Print to PDF printer, saves PDFs to `build/receipt-pdf`, and renders them for inspection. It also prints the supplied 80 mm YAML design fixture as `yaml-design.pdf`. It does not use live sales. Close an app using the same build output first, or run the test from a separate workspace copy. Thermal paper feed, cut, density and physical margins still require hardware validation.

The renderer follows the HTML preview's 2 mm page padding, proportional columns with 4 px gaps, compact 1.375 line height, dashed rules, inline descriptions, and numeric item prices. To refresh the exact YAML regression fixture using Admin Control's compiler, run `node tool/compile_receipt_fixture.cjs`. After the layout test writes its sample logo, `node tool/receipt_html_reference.cjs` renders the actual Vue preview component into `build/receipt-html-preview/reference.html` for comparison. These Node tools require the monorepo dependencies; they are not part of the POS runtime.

An owner or manager can open a paid receipt in **Sales**, select **Reverse**, and enter a reason. A designated register can record the full reversal offline and apply it to the current drawer. In live API mode, wait for the reversal to sync before returning payment. Refund card and QR tenders through their payment provider. The original receipt and the reversal can both be printed. Reversals become available after the Worker upgrade and a context refresh.

The sync worker runs while the designated register is open. In offline operations mode, it uploads the original timestamps, prices, taxes, and tenders through `capabilities.store_operations`. On a Worker with `capabilities.device_sessions`, the register renews expiring POS tokens using an installation key held in the OS credential store. If the register’s older token already expired before the upgrade, sign in once with a password to enroll its key.

An old submission can report `BILL_CLOSED` after its source bill was merged and the destination was paid. The live API sync worker reconciles this specific case only when the saved merge and acknowledged paid receipt account for every original item quantity, including documented voids, in the same profile and shift. It atomically archives the full job, merge, checkout request, and server receipt in `order_sync_reconciliations` before removing that exact obsolete queue entry. It does not alter sales or payments. Missing or conflicting evidence keeps the entry pending for review; `BILL_CLOSED` alone never clears it. Before manual recovery, take a consistent SQLite backup and validate a separate copy with `flutter test tool/reconcile_closed_orders_test.dart --dart-define=RECOVERY_DB=<copy> --dart-define=RECOVERY_BILL=<bill-id>`. This validation tool modifies only the supplied database copy and verifies all other business records remain unchanged.

Offline operations require the Worker update and migration `0065_pos_store_authority.sql`. The [development plan](DEVELOPMENT.md) covers pilot and hardware verification.

Username sign-in requires the Worker update and migration `0066_pos_staff_usernames.sql`. An owner or manager needs a valid saved session on the till for username sign-in. Staff can use their eMenu email on an activated till if the owner session needs renewal.

## Development checks

On Windows, press **F11** to toggle fullscreen. Press F11 again to restore the
previous window size and position. The shortcut works at any window size,
including while a text field or dialog has focus.
The fullscreen toolbar button appears only on Table plan and Sell, and is
hidden in compact windows below 800 pixels wide.

When the navigation rail cannot fit all its items, its bottom actions collapse
into **More (⋯)** beside the profile action. More contains Customer display,
Settings (for owners), Switch user, and Lock. In the mobile drawer, the Customer
display shortcut sits beside Lock.

### App branding

`assets/branding/pos_logo.png` is the source logo for the startup screen and
Windows/Android app icons. The splash appears while local storage and the register
initialize, without an artificial startup delay. Android also uses the logo on
its native launch screen, including Android 12 and later.

After replacing the source logo, run `pwsh -File tool/generate_branding.ps1` on
Windows to regenerate the multi-size Windows ICO and Android density assets.
Rebuild the application to include updated launcher icons.

### Checks

```text
dart run build_runner build
flutter analyze
flutter test
flutter build windows --release
```

To exercise paired Dart tills on two profiles through an offline day, split payment and replay against the local Worker, set `POS_DART_EXECUTABLE` to the SDK's `dart.exe` and run `npm run test:pos-api` from the repository root.


Settings and the sell-screen settings shortcut are available only to active
users with the `owner` role. Managers, cashiers, and staff cannot open Settings
or change the device mode.
Device mode is available in **Settings → Device mode**. POS mode is the default.
Mobile order mode allows taking/submitting orders and accepting online orders
when enabled for the POS profile. It hides sales history and shift/day screens
and blocks payment, closing sales, bill voids/reversals, paid-bill reopening,
cash-drawer access, and shift/day operations, including for owner accounts.
Existing operator permissions still apply. The choice is saved on this device
across restarts and profile changes. If the profile requires an open working day
or cashier shift, open it from a POS device before taking orders.

=========== run android
flutter run -d emulator-5554 --dart-define-from-file=config/production.json

=== buid apk
flutter build apk --release --dart-define-from-file=config/production.json

====== build apk small size
flutter build apk --release --split-per-abi --dart-define-from-file=config/production.json


=== buik apk rlease
flutter build apk --release --split-per-abi --dart-define-from-file=config/production.json

## Currency rounding

Migration `0126_currency_rounding.sql` must be applied before deploying the updated Worker. The Worker advertises `capabilities.currency_rounding`; updated store hosts advertise `store_currency_rounding`. Older clients continue with exact settlement, and old sales default to a zero adjustment.

An owner enables the profile policy at **Settings → Currency rounding**. GET/PUT `/api/integrations/pos/v1/settings/currency-rounding` require a profile-bound owner session. PUT takes `{enabled, version}`; concurrent edits return `SETTINGS_CHANGED`. The default is disabled. Other profile edits preserve the setting, including pending profile settings.

`currency_rounding_minor` is a signed settlement adjustment, separate from `split_rounding_minor`, invoice totals, taxes, discounts and tips. Rule `cash_secondary_v1` only permits all-cash tenders in the secondary currency, with no primary-currency, digital or change entries. Aggregate the secondary tender first; it must equal the exactly rounded conversion of `total_minor + tip_minor`. The adjustment must equal that tender converted back to primary minor units minus the invoice and tip. The server independently verifies both conditions. This is not a general underpayment tolerance or denomination-based cash rounding.

Example at 4,000 KHR/USD: invoice 417,950 KHR, tender 10,449 USD cents, adjustment +10 KHR, settlement 417,960 KHR, change zero. Invoice 417,970 KHR with the same tender records -10 KHR. The stored exchange rate and rule are retained for offline sync and reprints.

Checkout (including quick pay), store imports, acknowledgments, local/server receipts, sale history, public invoices, shift/day summaries, dashboard and exports expose the adjustment separately. Actual drawer counts use original-currency payments. Item revenue and tax calculations remain based on the invoice. Dashboard `conversion_rounding_minor` remains a separate reporting conversion reconciliation amount.

Reversals negate the original adjustment and payments even when the policy is subsequently disabled; `expected_currency_rounding_minor` guards the original amount. Reopening archives the paid snapshot and resets the active adjustment/rule; paying again evaluates the current policy.

Deploy the migration and Worker, rebuild the POS app, refresh designated hosts and paired tills, then enable the policy. Synchronize pending sales on all tills before disabling it. A queued rounded payment rejected by a disabled policy stays saved and unsynced for review; re-enable the policy to sync it, then disable it after all queues clear. No tender, invoice or adjustment is silently rewritten.
====
window exe build setup exe
powershell -ExecutionPolicy Bypass -File tool/build_windows_setup.ps1
