# Cloudflare D1, R2, and KV setup

Angkor eMenu uses native Worker bindings for these services. You do **not** need R2
S3 access keys when the API runs as a Cloudflare Worker.

## What you need

- A Cloudflare account with Workers enabled
- One D1 database, recommended name: `angkor-emenu`
- One R2 bucket, recommended name: `angkor-emenu-media`
- One Workers KV namespace, recommended name: `angkor-emenu-catalog-cache`
- The public hostname that will serve the API, for example `api.example.com`
- The production origins of the admin, public menu, and SaaS website

## Create the resources

From `apps/control`:

```powershell
npx wrangler login
npx wrangler d1 create angkor-emenu
npx wrangler r2 bucket create angkor-emenu-media
npx wrangler kv namespace create angkor-emenu-catalog-cache
```

The D1 command prints a `database_id`. Copy that value into `wrangler.toml`:

```toml
[[d1_databases]]
binding = "DB"
database_name = "angkor-emenu"
database_id = "YOUR_REAL_D1_DATABASE_ID"
migrations_dir = "migrations"
```

The R2 binding should be:

```toml
[[r2_buckets]]
binding = "MEDIA"
bucket_name = "angkor-emenu-media"
```

The catalog cache binding should be:

```toml
[[kv_namespaces]]
binding = "CATALOG_CACHE"
id = "YOUR_REAL_KV_NAMESPACE_ID"
```

For production images, open **Cloudflare Dashboard > R2 > angkor-emenu-media >
Settings > Custom Domains**, then connect a hostname that belongs to a domain in
the same Cloudflare account, such as `media.example.com`. Do not use the public
`r2.dev` development URL for production traffic.

Set the production origins and media URL:

```toml
[vars]
ALLOWED_ORIGINS = "https://admin.example.com,https://menu.example.com,https://example.com"
PUBLIC_ASSET_BASE = "https://api.example.com/media"
PUBLIC_MEDIA_BASE = "https://media.example.com"
```

`PUBLIC_MEDIA_BASE` has no path suffix: the API appends each R2 object key. If it
is omitted, Angkor eMenu safely falls back to the Worker `/media` route, which is
also used for local development. New uploads include a one-year immutable browser
cache policy because every upload receives a unique object key.

### API read caching

The Worker uses the existing `CATALOG_CACHE` binding. Entries expire after 24
hours. Publishing a change advances the restaurant's D1 catalog version, so the
next request selects a new key immediately. Catalog writes through the POS sync
API follow the same rule. A KV failure falls back to D1.

| Read path | Cache behavior |
| --- | --- |
| Public QR menu | D1 checks the active business and branch together. Named menus and fallback menus also check the selected root. KV serves the catalog for that restaurant, branch, menu, media configuration, revision and local schedule window. Price and banner starts and ends take effect as the restaurant clock crosses each boundary. Browsers revalidate with an ETag and can receive a bodyless 304. |
| QR analytics | Menu opens require no catalog label lookup. Events that reference products, categories or banners look up only the IDs in that batch. |
| POS register and Admin sales product picker | Authorized catalog browse pages share KV entries scoped to the restaurant, branch, effective profile selection, pricing and pagination. Text searches and individual product lookups read D1. The register revalidates its complete catalog on the first page and restarts a paginated download if its revision changes. |
| POS printers and Control catalog | Printer lists, Control branch and menu selectors, category and banner lists on the catalog screen, POS profile category and menu choices, product counts by category, and overview readiness counts use versioned KV entries. |
| POS customer directory | The register revalidates its in-memory customer and group lists after session and profile checks. D1 tracks changes to customers, group names and photo presence. Customer records stay out of shared KV. Apply migration `0136_pos_customer_directory_version.sql` before deploying this Worker. |
| POS online orders | The register revalidates its current orders and earlier pending orders independently. A matching revision skips the order list and count. Changes to orders or the labels displayed for their branch, table or group invalidate the list. Detail and review requests read live data. |
| Sales reports and dashboards | The Worker uses an internal named edge cache after access checks. D1 tracks changes to sales, lines, payments and report metadata. Repeat requests can skip the report scans. See [Selling reports](sale-reports.md#d1-reads-and-report-freshness). |
| Sales, Pending Sales and Selling Table Plan | Migration `0156_selling_list_cache.sql` enables branch-specific list revisions, maintained pagination totals and indexes for page reads. A branch write also refreshes the all-branches view. Table Plan caches the layout, open bills, daily paid totals and booking holds separately, then evaluates reservation times on each request. |
| QR receipts | A guest with a complete receipt polls its live status. Review transitions fetch the line decisions. |
| Booking and sales form options | Control bookings, mini-app table assignment, POS seating and the Admin sale form cache their table choices in private KV for up to 24 hours. A table, group or floor-layout edit changes the cache key for the affected branch. Booking pages also cache branch choices per business. The booking product picker uses the catalog revision and local pricing schedule. Saving a changed quote reads the requested products. |
| Booking Calendar and Booking Table Plan | The open workspace keeps up to four complete schedules in browser memory. Each refresh checks current access and a D1 revision for the selected branch or all branches. An unchanged schedule skips the booking query and pagination. Booking edits, table assignments and branch renames invalidate the affected schedules. The floor plan and timeline fetch current occupancy separately. |
| Booking Overview, List and Reports | After checking current access and the booking revision, the Worker can serve cached results even on a browser reload. List entries include the active filters, page and total. Reports cache counts by arrival date and status for the requested range. Overview advances upcoming arrivals by the clock, and an overdue list expires at the next matching checkout estimate. Booking and assignment changes invalidate the affected branch and all-branch results. Internal edge entries expire within 24 hours. |
| Checkout and operations | Table occupancy, booking availability, payment state, current permissions and checkout prices read live data. The Frappe integration continues to submit changes through the POS sync API. |

Custom-domain resolution and QR table-token validation use indexed live lookups
so reassignment, deactivation and token rotation take effect on the next visit.
The public plan directory reads current published offers. Super Control uses
the Control Worker service binding for administrative reads. Mini-app launches
check the current session and grants. Delivery queues and retry jobs read current outstanding work.

Menu analytics CSV exports execute only the selected dataset. The complete
dashboard still aggregates the requested period. Exact-count order lists,
long reporting periods, broad text searches, deep pages, catalog rebuilds
and full business backups can still read many rows in a single request.
The minute webhook job looks for expired pending work through the retention
index. Unused webhook configuration revisions are collected daily.

On a cold POS catalog page, the Worker retrieves kitchen and label printer
assignments together for the page's product IDs. Category and menu trees
can be reused across pages of the same profile. Register sales history reads
pending, paid and cancelled sales using their respective period filters.

#### POS rollout and verification

1. Apply the reviewed D1 migrations before promoting the Worker. Conditional POS
   reads depend on `0136_pos_customer_directory_version.sql` and
   `0138_d1_read_paths.sql`. Sales report caching requires `0148_sale_report_cache.sql`, booking options require `0150_booking_option_cache.sql`, and booking result caching requires `0152_booking_schedule_revisions.sql`. The Selling Dashboard and Cashier Shift Overview use migrations `0153_cashier_shift_picker_cache.sql` through `0155_cashier_overview_ledger_cache.sql`. Deploy the complete migration chain for the
   Worker version you are releasing. Use the
   [staged production rollout](production-deployment.md#6-staged-rollout-for-active-businesses).
2. After the Worker is promoted, update a pilot register. Build Windows Setup with
   `powershell -ExecutionPolicy Bypass -File tool/build_windows_setup.ps1` from
   `apps/pos`, or use the [POS build instructions](../apps/pos/README.md#saas-deployment-urls)
   for Android. Existing activations keep their saved API origin. Update the QR
   frontend separately to enable its lighter polling.
3. Use a test business and an authenticated POS profile to check each read path.
   The first fetch should return 200. Repeat page one with the same session,
   query parameters and its `ETag` in `If-None-Match`.

| POS read | Verify after rollout |
| --- | --- |
| `GET /catalog` | An unchanged catalog returns 304 with the same `X-Catalog-Revision`. A menu-specific request can return 200 when its shared KV page is cold. Change a visible product and confirm the next refresh uses the new revision and displays the change. |
| `GET /customers` and `GET /customer-groups` | Verify 304 for unchanged lists. Edit a test customer or group and confirm the affected lists reload under a new `X-Directory-Revision`. |
| `GET /online-orders` | Verify the current-order and earlier-pending queries separately with `include_total=0`. An unchanged query returns 304. A new or reviewed order returns fresh rows on the affected query. |
| `GET /manage/categories?management=1` | Confirm an owner or manager can open the native category editor and that a test change refreshes the selling catalog. |

The register reuses its in-memory copy after 304. After restarting or obtaining
a different session token, the first refresh can fetch the full list again.
The new indexes and order revision triggers trade additional storage and writes
for lower reads.

To identify the production queries consuming the most rows, run the following
from `apps/control`. The command reads account analytics. Compare equivalent
traffic periods before and after rollout, and check the account's daily total
under D1 Metrics. [Cloudflare D1 metrics](https://developers.cloudflare.com/d1/observability/metrics-analytics/)

```sh
npx wrangler d1 insights angkor-emenu --time-period 1d --sort-by reads --sort-type sum --limit 25
```

To verify a deployment, repeat the same public menu GET and inspect
`X-Catalog-Cache` and `ETag`. A warm response reports `HIT`. Sending its ETag
in `If-None-Match` returns 304 while the representation is current. D1 Row
Metrics and Query Insights show the impact under actual traffic. The local
1,000-product benchmark runs with `node --test tests/orders.test.mjs`.

## Apply and deploy

```powershell
npx wrangler d1 migrations apply angkor-emenu --remote
npx wrangler deploy
```

Then set `VITE_API_BASE_URL=https://api.example.com` in each frontend build.

## Local development

Local D1 and R2 use `.wrangler/state`; they do not touch production:

```powershell
npm run db:migrate:local
npm run dev:api
```
