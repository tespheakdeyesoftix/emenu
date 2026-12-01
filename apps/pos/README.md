# ePOS

Flutter register for ePOS API v1. Khmer is the default language. Use the language button to switch to English.

Run `emenu_pos.exe` from its Windows release folder with the bundled DLLs and `data` directory. Close the previous POS window before opening an updated build.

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

1. Sign in as the owner on the designated store register. Open **Store devices** and select **Make this the store register**. Choose the store Wi-Fi or Ethernet IPv4 address and copy a pairing code. The store register listens on TCP port 8879.
2. Activate a new till with the owner account and a profile in the same branch. Open **Store devices**, enter a till name, and paste the code within five minutes. Pair each additional till with a fresh code.
3. Enroll each staff member on the tills they use with their account password and a local PIN. Use **Store devices** on the designated register to disconnect a till.

While online, finish existing days, shifts, and held bills and sync their sales. On the designated register, open **Store devices** and choose **Enable offline operations**. This assigns branch writes to that register. Keep it running on the store network for paired tills.

During an internet outage, tills on the same profile share shifts and held bills and can settle sales and post cash movements. Profiles that use working days share the branch day. An owner or manager can close it after all linked shifts and bills are resolved. Each profile has its own drawer totals, and a held bill can carry to the next shift on that profile.

After an interrupted response, the till retries the same command. The store register uploads operations in order when internet access returns. A rejected upload appears under **Shift** with its error and a **Retry** button. Fix the reported access or data issue, then retry. To move the branch to another register, close the day and shifts, settle or discard held bills, wait for sync, and select **Release branch** while online.

If an operator loses access before a saved entry uploads, the owner can select **Approve sync** under **Shift** on the designated register. Review the entry and enter a reason. The register saves the approval locally and retries it in order. The entry keeps its original operator. Recovery requires migration `0067_pos_store_recovery.sql` and a Worker that advertises `store_recovery`.

## Sales and synchronization

Open the working day and cashier shift when the profile requires them. Enter the opening cash by currency. Select products and a table when required. Hold a bill to resume it from Sales, or enter the payment entries to complete the sale. The register saves the sale and its sync job together. Sales shows whether each local sale is pending, synced, or needs review, and opens its saved receipt. On registers using the live API workflow, sync the shift’s sales before entering the final counts and closing it.

The current cart saves automatically on the till for the signed-in operator. Unlock the same till to resume it after a restart. Use **Hold** to share the bill with other tills. If another till edited the held bill, use **Discard draft** in the cart and reopen the latest bill from **Sales**. Discarding the local draft keeps the shared bill available.

Configure the device under **More → Receipt printer**. The selection is saved locally. Windows graphics printing uses the driver's DPI and printable area; configure its roll to match the template's `paper_mm`. For an ESC/POS printer, enable the thermal option and enter its native DPI, printable width in dots, and left inset. Receipts are rasterized once at that resolution using the bundled Noto Sans Khmer variable font and regular/bold Battambang faces, with Arial-compatible Arimo for Latin text and Noto Sans Symbols 2 for symbols. ESC/POS sends graphics bands, not text code pages.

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


=========== run android
flutter run -d emulator-5554 --dart-define-from-file=config/production.json

=== buid apk
flutter build apk --release --dart-define-from-file=config/production.json

