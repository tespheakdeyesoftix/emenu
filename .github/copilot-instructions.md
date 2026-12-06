# Repository instructions

## Scope

- This is the monorepo for eMenu/ePOS. The Flutter POS application is in
  `apps/pos/`; run Flutter and Dart commands from that directory unless a task
  explicitly requires a monorepo command.
- The POS package name is `emenu_pos`. Treat Windows and Android as first-class
  targets. The Khmer locale is the default; English is the fallback.
- Read `apps/pos/README.md` before work involving setup, pairing, offline
  operations, printing, app updates, or platform builds.

## Working practices

- Inspect nearby implementation and tests before editing. Follow existing
  feature organization, naming, and state-management patterns.
- Keep changes focused and preserve existing behavior. Do not revert unrelated
  working-tree changes. The POS `pubspec.yaml` may already contain local changes;
  do not overwrite or broadly upgrade dependencies.
- Prefer small, typed helpers and existing abstractions over parallel utilities.
  Avoid `as any`-style escape hatches; Dart must remain type-safe.
- Use `dart format` on changed Dart files. Run the smallest relevant test or
  test file first, then expand validation only when needed.
- Do not commit secrets, local credentials, register databases, or generated
  deployment output. Use fixtures and in-memory Drift databases in tests.

## Flutter architecture

- Use GetX consistently: controllers extend `GetxController` or `GetxService`,
  feature bindings register dependencies, and `.obs`/`Rx` values drive reactive
  UI. Preserve existing controller lifecycle, disposal, and permanent-binding
  behavior.
- Features live under `apps/pos/lib/features/<feature>/`. Shared POS
  infrastructure belongs in `apps/pos/lib/core/` or `apps/pos/lib/shared/`.
  Keep API, database, synchronization, printing, permissions, and UI concerns
  separated.
- Startup and business switching live in `lib/main.dart` and
  `lib/features/register/register_controller.dart`. Database/profile switching
  must close old resources safely and preserve the active operator, cart, and
  cached register state unless the change explicitly requires reset.
- `part` directives split many large controllers and services; include new
  implementation pieces in the existing `part`/library structure rather than
  introducing unrelated package-level libraries.

## Register, data, and synchronization correctness

- Drift with SQLite is the local source of truth. Register schema declarations
  are in `lib/core/register_database.dart`; generated output such as
  `lib/core/register_database.g.dart` must not be hand-edited.
- When changing Drift tables or queries, update the source declarations and run:

  ```powershell
  dart run build_runner build
  ```

  Regenerate before analyzing or testing code that depends on the changed
  database API.
- Sales, held bills, shifts, working days, cash movements, and offline operations
  are sensitive to retries and duplicated requests. Preserve idempotency,
  command fingerprints, queued job order, and acknowledged/failed states. Do not
  silently rewrite totals, taxes, discounts, exchange rates, adjustments,
  payments, or server snapshots.
- Follow the existing API/online/offline fallback and permission guards. Mobile
  order mode and owner/manager/device permissions must remain enforced in both
  controller and UI paths.
- For local database recovery or migration work, require a consistent backup and
  validate against a copy. Never clear live sales or reset an offline host to
  bypass unfinished activity checks.

## UI and localization

- Keep the Khmer default and add English/Khmer translations through the existing
  translation system in `lib/ui/translations.dart` and feature translation
  files. Do not hard-code new user-facing strings when an existing translation
  key can be reused.
- Preserve small-screen behavior below 800 logical pixels and desktop behavior
  at wider widths. Existing stack-navigation, cart navigation, navigation rail,
  dialog, table-plan, and pull-to-refresh patterns should be reused.
- Use shared widgets and theme helpers for dialogs, fields, cards, navigation,
  loading state, and feedback. Keep mounted-context and async-dialog guards
  explicit.
- Currency, tax, quantity, and discount values are commonly stored in minor
  units. Use existing format and pricing helpers and test rounding boundaries.

## Printing and platform code

- Printing changes require caution: receipts may use raster/thermal printers,
  Windows PDF drivers, ESC/POS, and SUNMI hardware. Printer failure must not
  undo or automatically resubmit a completed sale.
- Native Windows behavior under `windows/runner/` requires a full Windows
  rebuild and app restart; hot reload/restart does not replace native executable
  code. Android native changes usually require rebuilding the APK.
- Exercise printer logic with existing receipt fixtures and tests. Physical
  thermal paper, cut, feed, and margins require hardware validation outside
  automated tests.

## Configuration and builds

- Use compile-time dart defines or `--dart-define-from-file=config/production.json`
  for API origin and deployment settings. A local or activated register keeps
  its saved API origin; rebuilding is not sufficient to change an existing
  register's saved configuration.
- `POS_DATA_PROFILE` selects an isolated local register database. Validate its
  format and never use it to access or clear another register profile.
- Run Windows setup and release commands from `apps/pos/`. Close active POS
  processes before rebuilding a release folder that may lock native DLLs.

## Validation

Run focused checks from `apps/pos/`:

```powershell
flutter analyze
flutter test test/<focused_test>.dart
flutter test
```

- Run relevant widget/unit tests for sales, shifts, table plans, receipts, pairing,
  or database changes instead of immediately running the full suite.
- Run `dart run build_runner build` after Drift schema or code-generation changes.
- Run Windows integration tests only for the platform behavior they cover, and
  avoid live-register data. A Windows receipt integration uses
  `flutter test -d windows integration_test/receipt_pdf_test.dart`.
- Before a release, use the documented Windows or Android build command and
  inspect the resulting app/configuration. Do not run destructive cleanup or
  delete app-support data as part of a normal validation pass.
