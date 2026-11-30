# POS mini apps

The client UI lives in `apps/mini-apps`. It is a separate Vue 3 web project. Booking UI is in `src/apps/Bookings.vue`; the read-only sales dashboard is in `src/apps/Dashboard.vue`. Flutter's generic launcher and WebView host live in `apps/pos/lib/features/mini_apps`. Selling, customers, shifts, and offline sales remain native.

## Local setup

1. Apply `npm run db:migrate:local` (migration `0119_mini_apps.sql`). Existing business subscriptions are unchanged. Both seeded apps and all branch assignments start disabled.
2. Start `npm run dev:api` and `npm run dev:super`. Super Control automatically starts and supervises its API; a separate `dev:super-worker` command is optional. Super Control runs its service-bound Control Worker in the same runtime, using the existing Control D1 state directory; this avoids cross-process RPC failures on Windows.
3. Start `npm run dev:mini-apps` (Booking, port 5177) and `npm run dev:mini-dashboard` (Dashboard, port 5178). Keep the URLs as `http://localhost:5177/bookings` and `http://localhost:5178/dashboard` in the catalog. Ports are separate origins even on localhost.
4. In Super Control → Mini apps, edit and enable the app globally. In Business detail → Branches → Mini apps, enable the app for the selected branch. Only Super Control exposes these writes.
5. Sign in to a POS profile for that branch and open **Apps**. A valid POS subscription is required. Bookings additionally requires an enabled business/branch booking configuration and the existing booking plan feature. Owners/managers can manage bookings; staff with Booking access can read them. Dashboard is restricted to owners/managers and is read-only.

For an Android emulator/device using the host computer's local servers, use `adb reverse tcp:5177 tcp:5177` and `adb reverse tcp:5178 tcp:5178`. Native POS must already reach its configured Control API. HTTP mini-app URLs are restricted to loopback, and cleartext traffic is enabled only in the Android debug manifest. Production uses HTTPS.

Windows requires NuGet CLI on PATH and the WebView2 runtime. The verified local NuGet executable is in the ignored `apps/pos/.tools/nuget` directory. For this checkout, prepend that directory to PATH before `flutter build windows`. The WebView plugin is pinned by `pubspec.lock`; its 6.2 beta API supplies the calling frame's origin and main-frame flag for validating the bridge on Android and Windows.

## Hosting and deployment

1. Apply the additive D1 migration in production first, using the existing database deployment process.
2. Configure `MINI_APP_ALLOWED_ORIGINS` on the **Control Worker** as a comma-separated list of exact HTTPS origins you own, for example `https://bookings.example.com,https://dashboard.example.com`. No wildcard matching. Production refuses unconfigured origins. Local development permits loopback HTTP and local catalog testing.
3. Deploy the Control Worker API, then Super Control.
4. Build/deploy `@menuflow/mini-apps` with its `CONTROL_API` service binding pointing to `angkor-emenu-api`. Attach a separate HTTPS hostname for each catalog app. One Worker deployment can serve multiple custom domains with the same bundle; the authenticated adapter selects the screen. The provided example hostnames are placeholders and must be replaced with your own domains.
5. Configure the production entry URLs in the Super Control catalog, enable them globally, then opt branches in. Release Flutter after the APIs and web hosting are live.

The web Worker proxies only `/api/mini-apps/*` to Control. It does not expose the POS bearer APIs or Super Control RPC. Keep this proxy on the same origin as the app so cookies are first party. Responses use no-store, a restrictive CSP, and no-referrer. Entry URLs contain no tokens or authorization codes.

The Apps screen is online-only and does not cache tenant data for offline use. Dashboard figures are branch-scoped cloud data; offline sales appear after syncing. Totals keep USD and KHR separate and include the existing reversal math. Open bill counts include all dates, matching the existing selling overview.

## Authentication and revocation

- Flutter holds the existing POS token. Its bridge exposes only `miniAppReady` and `miniAppClose`, and validates the exact origin and main-frame source. Navigation outside that origin, new windows, file access, and permission requests are blocked.
- `POST /api/integrations/pos/v1/mini-apps/:appId/launch` creates a random one-time code with a 30-second expiry. Only its SHA-256 hash is stored. Flutter returns that code over the bridge after the trusted page signals readiness.
- The page exchanges it with `POST /api/mini-apps/:appId/bootstrap`. Consumption and child-session creation use a guarded D1 batch. The resulting host-only HttpOnly SameSite cookie is Secure on HTTPS. Child sessions last at most 15 minutes and never exceed the parent POS expiry.
- Every child request joins the current parent session, active device credential, user password version, membership, POS profile grant, business/branch, subscription, catalog revision, and branch assignment revision. It ignores caller-supplied tenant/branch IDs. Booking writes repeat the live guard within the transaction that captures their webhooks.
- Catalog edits and branch assignment changes invalidate old child sessions and unredeemed codes. Turning a branch app off and on cannot revive them. Control sidebar switches do not participate in mini-app availability.
- The native host closes an app on lock, logout, operator/profile changes, backgrounding, or loss of connectivity; it revokes child credentials and deletes the app cookie. The web app checks its session every 30 seconds, and API authorization checks remain authoritative on every request. Expired codes and child sessions are purged by the existing minute scheduler.

## Data and extension points

The four new tables are `mini_apps`, `branch_mini_apps`, `mini_app_launch_codes`, and `mini_app_sessions`. Scope and permission checks are derived from their parent POS session and current domain permissions rather than accepting client-provided claims. Super Control catalog/assignment changes use `super_admin_audit_log`.

A catalog entry chooses a registered API adapter (`bookings` or `dashboard`). To add another app, implement its scoped API adapter and web component, extend the adapter validation and permission checks in `miniApps.ts`, and add a catalog entry on a new owned origin. The Flutter launcher stays generic. This release intentionally has no mini-app subscription mapping, third-party app marketplace, general-purpose native API proxy, or offline mini-app storage.

## Verification

- `npm run test:mini-apps`: isolated D1/Worker tests with two businesses and multiple branches; catalog/ownership checks, one-time code replay, origin restrictions, expiry, revocation, staff read-only access, sidebar independence, branch-safe booking details/status/table actions, webhook snapshots, and branch-isolated dashboard totals.
- `npm run test:pos-api`: POS API regression suite.
- From `apps/pos`: `flutter test test/mini_app_policy_test.dart test/register_test.dart test/register_layout_test.dart` checks origin attacks and existing native/offline/register flows.
- `npm run typecheck`, web Worker dry-run builds, `flutter analyze --no-pub lib/features/mini_apps`, and platform builds verify integration.

No production deployment is performed by these local checks. Existing local business permissions remain unchanged; the seed catalog remains disabled until configured.
