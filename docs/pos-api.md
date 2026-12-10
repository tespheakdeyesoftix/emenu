# eMenu POS API v1

## Admin Product Management

Admin Control's **Product Management** module contains Products, Category, POS Menu, Revenue Group, and Price List. Product pages, their components, and composables live in `apps/control/src/views/product_managements`; `Products.vue` is the new table list at `/products`. `/product-categories` manages categories separately. Existing `/catalog`, `/menus`, `/price-lists`, and revenue-group links continue to work. **Menu → Product Catalog** opens the existing catalog at `/catalog`; the Products actions menu contains column and export options.

`GET /api/admin/products` returns `{ products, page, page_size, total, has_more }`. It defaults to 20 rows, permits page sizes 1–100, and filters/sorts in SQL before pagination. Query parameters: `q` (literal name/code search, maximum 120 characters), `category_id` (includes descendants), `revenue_group`, repeated `tag_id` (match any), `active`, `allow_sale`, `published` (optional `0`/`1`), `menu_id`, `printer_id`, `printer_assignment` (`assigned`/`unassigned`), `sort` (`name`, `code`, `category`, `price`, `created`, `updated`), and `direction` (`asc`/`desc`). Menu assignment includes the selected menu's descendants and respects product exclusions. Printer filters include KOT and Label printers; `unassigned` means neither type is assigned. Assignment filters use `EXISTS` to avoid duplicate product rows. Rows contain compact product data, category names, tags, URLs, amounts in the business currency, and current product flags. Full editor data remains available through the existing single-product catalog read; product create/update routes remain compatible.

`GET /api/admin/products/options` returns tenant-scoped `categories` (with direct product counts and inherited-default configuration), `revenueGroups`, Product document-series choices, `menus` (`id`, `parentId`, `name`), and KOT/Label `printers` (`id`, `name`, `type`). Options and untagged counts use revision-based catalog caches. Tag-filtered counts remain live because standalone tag assignment may not increment that revision. All queries and category/menu descendants are restricted by business ID; product data is shared across the business rather than assigned to a branch. Module/page visibility and existing plan eligibility apply to both endpoints. Existing Catalog plans include the new Products and Category pages. No database migration or POS app update is needed for this module.

The Products UI uses the Sales list's single filter row and bottom pager with 20/50/100 rows per page, moving overflow filters into Advanced Filters (a bottom sheet on mobile). Quick-filter chips above the filter row offer All Products, Published, Unpublished, Active, Inactive, Featured, Missing Photo, and Missing Price. Presets preserve search/category/assignment filters; All Products clears filters. Quick filters are applied in SQL before paging and included in export queries, without separate per-chip count requests. Category, revenue group, menu, and printer choices are searchable. Last updated is shown as relative time, with the exact timestamp on hover. Search is debounced by one second; column selection/order is stored per business and user. CSV/Excel exports include selected columns for the current page or all filtered records and retain exact timestamps. Full exports page through matching records and reject changed counts or repeated records rather than silently producing an incomplete file.

Additional product query parameters `featured`, `missing_photo`, and `missing_price` accept `0`/`1`. Missing Photo requires no image URL, primary media object, or gallery image. Missing Price requires no positive base price, price range, or price-list entry. The inverse (`0`) selects products with a photo/configured price. These filters combine with the existing tenant-scoped filters and count cache.

### Admin category reads

`GET /api/admin/categories` returns `{ categories, page, page_size, total, has_more }`. Page sizes are 20 (default), 50, and 100. Filters are `q` (maximum 120 characters), `active` (`0`/`1`), `sort` (`name`, `created`, `order`), and `direction` (`asc`/`desc`). `view=list` returns all matching levels as a flat paged list. `view=tree` without search returns only roots; `parent_id` requests only that parent's direct children, also paged. Tree search returns matching categories at any level as flat results. Each row includes its parent name, direct child/product counts, editor fields, image URL, and creation timestamp. Every query, join, count, and child request is restricted to the authenticated business.

The Categories page has Sales-style filters and a bottom pager. Its actions menu switches between List view and Tree view. The selected category view and Products page size are saved in local storage per business/user and restored before the initial read; invalid or unavailable storage falls back to List view and 20 products. Product thumbnails show a text avatar when no usable image exists. Expanding a node fetches that branch; further children use Load more, and loaded branches are reused until refreshing or changing the query. Category editor options use `GET /api/admin/categories/options` (parent/default metadata, revenue groups, and product code series), fetched only when opening Add/Edit. Existing category create/update/delete routes remain unchanged. No migration is needed for these reads.

### Admin product bulk actions

`POST /api/admin/products/bulk-actions` accepts `action` (`delete`, `assign-printer`, `remove-printer`, `assign-menu`, `remove-menu`, `bulk-edit`), `productIds` (1–1,000 IDs), and `targetIds` (1–1,000 printer/menu IDs for assignment actions). Every product and target must belong to the authenticated business. Existing product page permissions and read-only restrictions apply.

`bulk-edit` takes `changes: [{ field, value }, ...]` for every selected product. The legacy single `field`/`value` body remains supported. Fields must be distinct, and every change is validated before any write. Editable columns and constraints are defined in `shared/productBulkEdit.ts`: localized names, description, unit, category, revenue group, active/sale/publishing/POS flags, rating, calories, preparation minutes, and sort order. Booleans require JSON booleans; numbers enforce range/integer constraints, and optional numbers accept `null` to clear. Category references must belong to the business, and revenue groups must be enabled in that business. IDs, audit fields, pricing structures, media, and routing links cannot be changed through this action. Changing `name_km` also updates the main product name. All fields are updated together with catalog revision invalidation in one batch; saved sale-line snapshots remain unchanged.

The Products selection toolbar sticks to the bottom of the scrolling page, above mobile navigation. It offers all bulk actions, page selection, and clear selection. Bulk Edit supports adding/removing field rows and inputs matched to each field's type, including autocomplete for categories and revenue groups. The delete warning uses multiline text. All current Admin Control combobox usages go through `DebouncedCombobox.vue`: typing remains immediate, local filtering and remote query events wait one second, and selection remains immediate. Pending searches are cancelled on close/unmount. Existing server search delays are removed where they would stack with this debounce.

Printer assignment inserts missing links without replacing existing links. Removal deletes only links between the selected products and selected printers. KOT and Label printers are supported; the kitchen switch reflects remaining KOT assignments. Menu assignment supports every non-deleted menu, including group menus, preserves other assignments, and clears exclusions for the selected product/menu pairs. Menu removal deletes only the selected product/menu links; selecting a group does not remove its child menu assignments unless those children are also selected. Other product assignments and exclusions remain unchanged. All mutations refresh the catalog revision.

Deletion checks both POS sale lines and online-order lines. Unused products are hard deleted. Products with transactions retain their records with `deleted_at` set and `is_active`, `allow_sale`, and `is_available` cleared. The Products list excludes these records; existing transaction snapshots remain intact. The response contains `deletedIds` and `softDeletedIds`. Migration `0176_product_soft_delete.sql` adds the nullable timestamp. The UI selects the current page, clears selection when the result page changes, and requires confirmation before deleting.

## POS exchange-rate history

Manage business-wide POS rates in **Selling → Exchange Rates**. Each change adds an immutable `currency_exchanges` record; correct an incorrect rate by adding another record. The Business Information exchange-rate setting continues to control the public eMenu site.

`GET /api/admin/pos/currency-exchanges?page=1&page_size=50` returns `currency_exchanges`, `page`, `page_size`, `has_more`, and `current_rate`. History is ordered by `created_at DESC`, with insertion order breaking timestamp ties. Each record includes `id`, `from_currency`, `to_currency`, numeric `exchange_rate`, exact-text `exchange_rate_decimal` and `inverse_rate_decimal`, `created_at`, `created_by`, and `created_by_name`. Timestamps are UTC ISO strings. The admin UI displays dates day first in the business time zone.

`POST /api/admin/pos/currency-exchanges` requires an admin bearer session, an active subscription, and a stable `Idempotency-Key`. The admin form fixes From to the business main currency and To to the secondary currency; it always asks for **KHR per 1 USD**. Send `{"base_currency":"KHR","khr_per_usd":"4100"}`. A USD main currency stores `4100` directly; a KHR main currency stores `1/4100` calculated to 60 decimal places, with the exact entered `4100` retained in `inverse_rate_decimal`. Entering `4010` uses `1/4010`. Quote inputs range from 1 through 1,000,000,000. If the supplied base currency no longer matches the business, the API returns 409 `SETTINGS_CHANGED`; reopen the form. Business, date and actor are assigned by the server. A new record returns 201; retrying the same operation returns the original record with 200. Reusing the key with different data returns 409. PUT, PATCH and DELETE are unavailable, and database triggers prevent editing or deleting history independently of the API.

For compatible callers, the original body containing only `from_currency`, `to_currency`, and `exchange_rate` remains accepted. That form means **1 from-currency = rate to-currency**, supports distinct USD/KHR pairs, and accepts positive rates from `0.000000001` through `1000000000`. It does not automatically invert the supplied quote. Do not mix the two request shapes. Send decimal text to preserve precision.

These management routes inherit owner/manager and authorized Super Admin support access, tenant isolation, POS subscription eligibility, and the Selling module/`currencyExchange` page visibility rules. Tenant deletion may remove its complete history with the business.

**Users and Permissions → Items & pricing → Allow change currency exchange rate** controls `allow_change_currency_exchange_rate` in the existing users permission JSON. Owners always have the grant; staff and managers default to false until explicitly enabled. Both admin and register exchange-rate writes enforce the current grant and return 403 `PERMISSION_DENIED` when denied. Revoking it takes effect on existing sessions; old admin clients that omit this new field preserve its saved value. Reading the current rate remains available. Authorized Super Admin support sessions retain their existing support access. The admin history response includes `can_change_exchange_rate`, which controls whether the Add action is shown. No schema migration is needed.

Every signed-in operator can use **Sell or Table plan → ⋮ → Change exchange rate**. Owners can also open the editor from **Settings → Sales & payments**. `POST /api/integrations/pos/v1/settings/exchange-rate` accepts `{"base_currency":"KHR","khr_per_usd":"4100"}` and a stable `Idempotency-Key`. Enter riel per US dollar from 1 through 1,000,000,000. A USD-based business saves the entered rate directly. A KHR-based business saves its reciprocal and keeps the exact entered quote in `inverse_rate_decimal`. The server takes the actor ID and name from the authenticated account. Reopen the editor if the base currency has changed.

Each successful insert from Control or POS sends `exchange_rate.changed` on the native POS WebSocket to signed-in registers across the business. A register reads the latest quote from `GET /api/integrations/pos/v1/settings/exchange-rate`. Regular register refreshes also pick up missed changes.

Rate inputs accept at most 80 characters, including the decimal point; a plain `0.…` quote can therefore contain up to 78 decimal places. The exact entered decimal is stored as TEXT, and reciprocal quotes are calculated with integer arithmetic to 60 decimal places. Send rates as JSON strings, since a JSON number may already have lost precision before reaching the API. For `1 KHR = 1/4027 USD`, prefer entering `from_currency: "USD"`, `to_currency: "KHR"`, `exchange_rate: "4027"` to preserve the exact source quote. The derived KHR-to-USD context rate is `0.000248323814253786938167370250807052396324807549043953315123`. The fraction has an infinite decimal expansion; a finite reciprocal is an approximation. Literal fractions such as `"1/4027"` are not accepted as rate input.

`GET /api/integrations/pos/v1/context` retains the existing `business.secondary_exchange_rate` decimal-string field. It now resolves the latest exchange record for the authenticated business, converting direction when needed to match `business.currency` → `business.secondary_currency`. With no history, it falls back to the existing business rate. The admin `current_rate` also reports `source` (`history` or `business`), `record_id` and `created_at`; prefer `exchange_rate_decimal` over its numeric convenience value. New online sales and cashier shifts use the same resolved rate. Existing sales, shifts, refunds and imported offline snapshots retain their saved rates. The register, payment dialog, receipt previews and reprints show the reciprocal when the saved rate is below one. For example, a KHR-based rate of `0.00025` displays as `1 USD = 4,000 KHR`. Displayed quotes use up to six fractional digits. Conversion uses the saved decimal.

The additive local schema changes are `0141_currency_exchanges.sql`, `0142_pos_exchange_rate_precision.sql`, and `0143_business_exchange_rate_precision.sql`. The latter two retain exact decimal quotes alongside legacy numeric values; old history rows continue to use their existing values. The latest-rate lookup uses the business/date index rather than scanning history.

Use this API to connect a register to eMenu. The register selects a POS profile, reads the eligible catalog, saves open bills, and records completed payments. The profile determines which branch, tables, and operating controls the register uses. Register apps render and print receipts and handle payment processing.

The [OpenAPI 3.1 contract](pos-api.openapi.json) defines the complete request and response shapes. The [catalog sync](pos-catalog-sync.md) and [online order](pos-online-orders.md) integrations use their existing endpoints and credentials.

## Native POS bookings

Admin Control sale details (`GET /api/admin/pos/sales/{id}`) include a nullable `booking` card summary with `id`, `status`, `arrivalDate`, `arrivalTime`, and `pax`. The indexed sale link is scoped to the current business and branch and read live so booking status changes remain visible even when bill data is cached. Opening the card reads the existing single-booking workspace endpoint and follows Bookings page permissions; private guest contact details and notes are not included in the card payload. Public invoice shares do not include booking data.

A register can list branch arrivals, resume a check-in, link the existing POS sale and check a party out. The operation holds the primary and combined tables together. The booking handoff guide covers current prices, revisions, stable sale keys and recovery after a lost response. [Booking handoff for POS registers](booking-pos-api.md)

## Native POS online orders

Use the current profile-bound POS session for these routes under `/api/integrations/pos/v1`. No third-party integration key is required.

| Method and path | Purpose |
| --- | --- |
| `GET /online-orders?posting_date_from=YYYY-MM-DD` | Page through orders dated on or after the current POS working date in the profile branch |
| `GET /online-orders?status=submitted&posting_date_before=YYYY-MM-DD&include_total=0` | Poll earlier pending orders. Revalidate with the page ETag and follow `has_more` when the list changes. |
| `GET /online-orders/{id}` | Read the order header, line IDs, portions, price lists, modifiers and notes |
| `PATCH /online-orders/{id}` | Accept, complete or cancel; accepted item reviews include every line's accepted/rejected decision |
| `GET /online-orders/ws` | Upgrade to WebSocket for branch-scoped `order.submitted` notifications |

The Flutter app stages accepted items in POS and updates the online order only after POS submission succeeds. Identical reviews can be retried; conflicting reviews return 409. The API verifies the business, current profile branch, session and profile access. The existing third-party online-order endpoints retain their separate integration-key authentication.

To reaccept rejected items on an accepted order, send `status: "accepted"`, `reaccept: true`, and the complete `products` decision list after submitting the new items in POS. Previously accepted items must remain accepted; only rejected items can be promoted. Completed and cancelled orders cannot be reaccepted. This option is available only through native POS authentication. Repeated identical reaccept requests are safe to retry.

## Table plan layout configuration

The Table Group field `table_layout_config` stores a versioned JSON object (nullable JSON text in D1). Migration `0124_table_layout_config.sql` adds it and `table_layout_revision`, initially 0. Existing groups have no layout and continue using the grid. Layouts belong to a group and are shared across profiles/devices using that group.

All routes below use the current profile-bound POS bearer token under `/api/integrations/pos/v1`. They enforce business, branch, active group, the active profile's `table_group_ids`, and current profile access. Table-disabled profiles receive an empty list and cannot read/save individual layouts. Ordinary authorized profile operators may save; no separate device enrollment or manager role is required. `GET /context` exposes `capabilities.table_layout_config: true`.

| Method and path | Purpose |
| --- | --- |
| `GET /table-groups?page=1&page_size=100` | Paginated groups in profile order, including empty groups and parsed layout JSON |
| `GET /table-groups/{id}/layout` | Read one group's latest layout and revision |
| `PUT /table-groups/{id}/layout` | Replace the whole layout, or clear it with `null` |

GET-one and PUT return `{ "id": "patio", "name": "Patio", "branch_id": "branch-id", "table_layout_config": null, "table_layout_revision": 0 }` (with saved values after PUT). The list wraps these records in `table_groups`, with `page`, `page_size`, and `has_more`. Continue paging until `has_more` is false. Join placements to `GET /tables` by `table_id == id` for labels, occupancy, pending bills, and assigned bookings.

PUT requires `Content-Type: application/json`, `Authorization: Bearer <profile-token>`, and `Idempotency-Key: <unique-key>` (8–128 ASCII letters, digits, underscores or hyphens). Example body:

```json
{
  "revision": 0,
  "table_layout_config": {
    "version": 1,
    "canvas": { "width": 1200, "height": 800 },
    "tables": [
      { "table_id": "table-a", "x": 40, "y": 60, "width": 160, "height": 100, "shape": "rounded_rectangle" }
    ]
  }
}
```

Coordinates and dimensions are finite numbers in logical canvas units, independent of screen pixels. Canvas/table dimensions range from 1 to 10,000; x/y range from 0 to 10,000. Every placement must fit within the canvas. Supported shapes: `rectangle`, `rounded_rectangle`, `circle`, `oval`; circles require equal width/height. Up to 500 unique active table IDs from this group are allowed, within the API's 128,000-byte request limit. Partial/empty placement lists are valid; the client must keep unplaced tables accessible. Labels, bills and statuses belong to `/tables`, not layout JSON. Unrecognized properties are not persisted.

Optional appearance fields are saved in the same revision: `canvas.background` accepts `plain`, `wood`, `tile`, `brick`, `concrete`, `terrazzo`, or `garden`; each placement may include `background_color` as `#RRGGBB` (normalized to uppercase). Omit these fields to restore defaults. Custom table fills apply to vacant tables; active tables keep operational status colors. Existing geometry-only layouts remain valid. No additional database migration is needed. Deploy the updated Worker before using appearance controls on remote installations.

Uploaded floor-plan images use two additional profile-scoped routes:

- `POST /table-groups/{id}/layout/images`: JSON `{ "image": "<base64 PNG>" }`, optimized PNG at most 2 MiB and 2400 pixels per side; request body limited to 2,800,000 bytes. Returns HTTP 201 `{ "id": "<64-character SHA-256>", "width": 2400, "height": 1600 }`. Uploads are content-deduplicated, so retrying is safe without an idempotency key. Upload alone never changes the saved layout or its revision.
- `GET /table-groups/{id}/layout/images/{imageId}`: returns `{ "image": "<base64 PNG>" }` after checking the current profile's business, branch, active group and allowed group list. Images have no public URL.

Set `canvas.image` to the returned reference in the normal revision-checked layout PUT. The server checks the stored dimensions and exact business/group ownership. Omit `canvas.image` to remove it. Existing images are retained so drafts, replacements and retries do not invalidate other references. A preset and an image may coexist in the wire format; POS displays the image proportionally above the preset and clears its image reference when a preset is chosen.

The POS picker accepts PNG, JPG and static WebP up to 8 MiB and 4096 pixels per side, validates dimensions before decoding full pixels, and re-encodes to an optimized PNG. Its suggested dimensions follow the canvas aspect ratio. It uploads image bytes separately from the 128,000-byte layout JSON limit.

Floor plans are stored as AES-GCM ciphertext in MEDIA, with a domain-separated key derived from AUTH_PEPPER and object path authenticated as additional data. This prevents the bucket's public image CDN from exposing floor-plan pixels. Keep AUTH_PEPPER stable; changing it requires re-encrypting stored floor plans. No database migration or additional bucket binding is needed.


Saving increments `table_layout_revision` atomically. Send the last fetched revision. Stale saves return `409 TABLE_LAYOUT_CONFLICT`; a concurrent transaction guard can return `409 STATE_CONFLICT`. Reload and let the operator resolve the conflict, without silently overwriting. Retry an uncertain save using the same key and exact body; changed edits require a new key. Reusing a key for a different request returns `409 IDEMPOTENCY_CONFLICT`. Invalid JSON/geometry/membership returns 400, inaccessible groups 404, expired authentication 401, and a read-only subscription 402 on writes.

Editing and saving require an online connection to the API. Save directly to these endpoints, including when the branch has an offline sales authority. Do not queue layout writes as offline sales/store operations. A cached saved layout may be used for display; it is not proof that a new save succeeded. The POS implementation prompt is in [pos-table-plan-prompt.txt](pos-table-plan-prompt.txt).

Apply the migration to the target database before deploying the updated Worker. This change supplies the backend and prompt; it does not modify the Flutter POS app.

## Set up a profile

For local development, run `npm run db:migrate:local` and `npm run dev:api` from the repository root. The local API is `http://localhost:8787`. Use the HTTPS Worker origin supplied by the business for other environments.

Use an existing eMenu Control owner or manager session for setup. Send its bearer token to `/api/admin/pos`.

| Method and path                                          | Purpose                                                               |
| -------------------------------------------------------- | --------------------------------------------------------------------- |
| `GET /profiles`, `GET /profiles/{id}`                    | Read profile settings and any queued configuration                    |
| `POST /profiles`, `PATCH /profiles/{id}`                 | Create, update, or deactivate a profile                               |
| `GET /profiles/{id}/grants`, `PUT /profiles/{id}/grants` | Read or replace explicit staff grants with `{"user_ids":["user-id"]}` |
| `GET /profile-users` | List this business's user IDs, names, emails and roles for profile selection |
| `GET /payment-types`, `POST /payment-types`              | List or create business payment types                                 |
| `GET /payment-types/{id}`, `PATCH /payment-types/{id}`   | Read a payment type or rename it                                      |
| `GET /customers`, `POST /customers`                      | List or create customers by name and optional `external_reference`    |
| `GET /customers/{id}`, `PATCH /customers/{id}`           | Read or edit a customer                                               |

In Admin Control, the POS profile editor has a **Users** tab when creating or editing a profile. Select staff from the current business; owners and managers retain automatic access. The tab uses the existing `pos_profile_grants` links, so changes also appear under **Users → POS profile access**. The editor saves the profile before replacing changed grants. If the grant request fails, it retains the saved profile ID and selections so retrying Save updates the same profile.

Create payment types first, for example `{"name":"Cash USD","kind":"cash","currency":"USD"}` and `{"name":"Cash Riel","kind":"cash","currency":"KHR"}`. Use their returned IDs in the profile. Valid kinds are `cash`, `card`, `qr`, and `other`. Each profile entry requires a single `currency` of `USD` or `KHR`. If the payment type has its own currency, the profile must use that currency. Use two payment types to accept both currencies. Changes to a payment type's kind or currency are blocked while affected profiles have open activity or their branch has an offline register owner. Unused payment types and profiles in other branches remain editable. For existing entries that accepted both, the migration uses the business's primary currency.

```json
{
  "name": "Patio register",
  "branch_id": "replace-with-branch-id",
  "config": {
    "working_day_enabled": true,
    "cashier_shift_enabled": true,
    "table_mode": "optional",
    "table_group_ids": null,
    "catalog_mode": "category",
    "selected_ids": null,
    "default_menu_id": null,
    "payment_types": [
      { "id": "replace-with-cash-usd-id", "currency": "USD" },
      { "id": "replace-with-cash-khr-id", "currency": "KHR" }
    ],
    "default_payment_type_id": "replace-with-cash-usd-id",
    "default_customer_id": null,
    "tax_mode": "inclusive",
    "tax_rate_bps": 1000
  }
}
```

Omitting or clearing the default customer selects the business’s walk-in record. The default payment type is a preselection for the register. Every checkout entry specifies its payment type and currency. The profile must use the assigned currency for fixed-currency methods. Enable at least one payment type in the business currency and at most one cash type per currency.

Table modes are `disabled`, `optional`, and `required`. Set `table_group_ids` to distinct active group IDs from the profile’s branch in display order. Null or omitted uses all active groups in branch order. Set `prompt_guest_cover` to prompt the operator for guest count. The `table_status_colors` object accepts six-digit hex colors for `vacant`, `occupied`, `bill_requested`, `hold`, and `booked`. The profile API supplies defaults for omitted colors.

A table sale can save `guest_cover` as an integer from 1 to 1,000. Removing the table clears the count. A confirmed Control booking with an assigned table appears as `booked` from 30 minutes before arrival through two hours after arrival. Table responses include the reservation arrival and party size during that window. An open sale takes priority over a booking. The Flutter register shares held orders and bill requests through the designated store register.

Use `catalog_mode: "menu"` with menu IDs or `"category"` with category IDs. A null or omitted `selected_ids` includes all active roots and their descendants. An explicit list includes the selected active nodes and descendants. For menu profiles, set `default_menu_id` to an active top-level menu explicitly listed in `selected_ids`, or `null` for no default. Product availability, branch portions, menu assignments, and price lists come from eMenu’s existing catalog.

Send `config.tax_rules` as an array of named rules. Each rule has three tax levels with percent rates from 0 through 100, discount switches, and switches to include earlier levels in its base. A rate of zero leaves the level inactive for clients that apply the rule. Each rule sets its own `tax_mode` to `disabled`, `inclusive`, or `exclusive`. Rules submitted without `id` receive one from the API. Reuse it when editing that rule.

The setup API and `GET /context` return the array in `config.tax_rules`. Send an empty array to clear the rules.

Save `config.default_tax_rule_id` with the ID of a rule in this profile, or `null` to clear the selection. Profile responses include that ID and the full selected rule as `config.default_tax_rule`. Removing the selected rule clears the default. An omitted array on a profile update retains the saved rules. Registers use the latest saved tax settings while editing a bill, including when the profile has a pending update. Bill writes with lines recalculate with the same rule. Paid sales retain their recorded tax amounts.

A profile belongs to one branch. A `PATCH` with `config` replaces the full configuration. The API returns `pending_config` while a shift or unpaid bill is open, and promotes it after the last such activity closes. The register uses the latest saved tax settings during bill edits. Accepted payment methods, their order, customer requirements, and the default payment method also take effect immediately from the latest saved configuration, including for existing unpaid bills. This does not promote unrelated pending settings, reprice requested bills, or rewrite opening floats and recorded tenders; shift reconciliation retains its captured payment configuration. For a profile already using menus, newly selected menus and a valid default menu take effect in `GET /context`, the catalog, and sale pricing while the update is pending. Menu removals and catalog mode changes take effect when the pending profile is promoted. An owner or manager can deactivate an idle profile. Paid bills keep the receipt and amounts captured with them.

### Shared sale types

Manage sale types in Admin Control under **Selling → Sale types**. The list lives once per business in `businesses.selling_settings_json.sale_types`, with stable `code`, editable `name`, `enabled`, `require_table`, and `sort_order`. Every profile shares the list; profiles store only `config.default_sale_type`. Initial types are `dine_in` (Dine In), `take_away` (Take Away), `delivery` (Delivery), and `pickup` (Pickup). Existing sales and profile defaults backfill to `dine_in`.

`require_table` is the **Require table selection** checkbox for each type. It defaults to `false` for existing JSON records and newly added types. PUT accepts booleans only; omitting it preserves the saved value for existing codes. Admin/profile options, admin sale form context, `business.sale_types`, and `allowed_sale_types` expose the flag. This update saves and exposes the configuration only; the POS project must consume it. Existing API table validation and profile `table_mode` behavior are unchanged.

Owners and managers use `GET /api/admin/pos/sale-types` and `PUT` the same endpoint with the full `sale_types` array and returned `revision`. Array order sets the display order. Stale revisions return 409. Keep existing codes and disable unused types instead of deleting them. A current or pending profile default must remain enabled. Updates preserve unrelated keys in the business selling JSON. The profile options API returns this shared list, and `GET /context` includes it under `business.sale_types`.

Send `sale_type` when opening, submitting, editing, or checking out a sale. Omission on a new sale uses the active profile default; omission on an existing sale preserves its saved type. Online requests may select enabled types from the current business. Existing bills retain a disabled saved type, and authorized offline imports may use a known disabled type to preserve queued orders. Unknown or foreign-business codes are rejected. Requested bills cannot change type until Cancel Print Bill. Splits and reversals preserve the original type. Sale responses expose `sale_type` and `sale_type_name`, and both business and register sale lists accept `sale_type` as a filter.

### Allowed sale types per POS profile

In the profile editor’s General Info tab, select **Allowed sale types** and choose the default from that selection. **Allow all enabled sale types** is on for existing/new profiles. Unchecking an individual type changes the profile to a custom selection; removing the current default selects the first remaining allowed type in the editor. At least one enabled type is required.

`config.allowed_sale_types` is `null` (or omitted on older saved profiles) to allow all enabled business types, including future additions. An explicit array such as `["delivery", "pickup"]` restricts the profile to those shared business codes. No extra table or migration is required. An omitted field on profile updates preserves the saved selection; send `null` to restore all mode. Empty arrays, duplicates, unknown/foreign-business codes, and a default outside the enabled allowed selection return 400. Known disabled codes may remain in saved lists so unrelated profile edits still work; they are excluded from new-sale choices until enabled again.

`GET /context` returns the active codes under `profile.config.allowed_sale_types` and the resolved enabled records under top-level `allowed_sale_types`. Use that top-level list for sale-type choices. `business.sale_types` remains the full shared business catalog. Restrictions follow normal profile staging: while a shift or unpaid bill is open, edits appear in `pending_config` and become active when the pending settings are promoted.

Online creation, submission, type changes, and checkout reject a newly selected disallowed type. Existing bills retain their saved type when it is unchanged; historical reversals and splits also preserve it. Authorized offline imports continue to accept known business types for queued transactions, including types disabled or removed from the profile selection since the transaction was created. Unknown codes are always rejected. POS application code is unchanged.

### Document series

Admin Control **Selling → Document series** manages one business-owned `document_series` table. Each row has `id`, `business_id`, `name`, `table_name` (`working_days`, `cashier_shifts`, `sales`, or `orders`), `template`, `reset` (`yearly`, `monthly`, `daily`, `continues`), `digits`, and `current`. Internal `current_period`, `counter_epoch`, `allow_duplicate_numbers`, `revision`, and timestamps support manual resets and concurrent offline reservations. `current` is the last allocated number and includes reserved offline numbers; it is not a count of completed transactions.

Owners/managers use `GET/POST /api/admin/pos/document-series`, `GET/PATCH/DELETE /api/admin/pos/document-series/{id}`, and `POST /api/admin/pos/document-series/{id}/reset`. Updates require the returned `revision`. Reset accepts `{ "revision": 1, "expected_current": 25, "current": 100 }`; the next number is 101. Concurrent issuance or edits return 409. `minimum_current` is 0. `previous_highest` is the highest previously issued/reserved value for today's rendered prefix and is advisory. A lower reset succeeds with a `warning`, sets `allow_duplicate_numbers: true`, and starts a fresh counter epoch; the next allocation uses current + 1 even when that number has been used before. Resetting to or above `previous_highest` restores normal duplicate avoidance. Negative, fractional, nonnumeric and out-of-range values are still rejected. Document numbers are display/reference labels and may repeat; always identify a sale, working day or cashier shift by its unique `id`. Referenced active and pending profile settings prevent deletion; a series with allocations also keeps its document table fixed. Tenant ownership and document table are checked on every profile selection and allocation.

Templates support `{YYYY}`, `{MM}`, `{DD}`, `{YYYYMM}`, and `{YYYYMMDD}` from the business/working date. Examples: `WD-{YYYY}-` with 4 digits gives `WD-2026-0001`; `INV-{YYYYMM}-` with 6 digits gives `INV-202611-000001`. Date tokens are optional for every reset mode. Include a sufficiently specific date in the prefix to restart numbering each period. Normally, with a fixed or repeating prefix (for example `INV-`), the allocator continues above previously issued/reserved numbers. An explicit reset below `previous_highest` allows reuse for that series, including subsequent period resets. Continuous series keep counting across periods. Periods already allocated resume above their previous reservations, including when processing a backdated working day. Profiles selecting the same series share its counter across branches. Normal numbering respects existing ranges with the same rendered prefix to avoid overlap between series. After a duplicate-permitting reset, only allocations in that series's new epoch/period constrain the next counter. Earlier reserved ranges remain valid, and their snapshots and previously issued documents remain unchanged. Resource IDs and command idempotency keys remain unique. QR order numbers are unchanged.

Profile configuration adds:

```json
{
  "working_day_series_id": "ds_...",
  "cashier_shift_series_id": "ds_...",
  "sale_series_id": "ds_...",
  "allow_close_working_day": true,
  "sale_document_number_on": "print_bill"
}
```

The sale series is required. Working-day and cashier-shift series are required when working days are enabled. The cashier-shift series is also required when shifts are enabled independently or by cash floats. Omitting these settings while editing a profile preserves its saved selections. New profiles must select series from the current business. Profile options include `document_series`, and `GET /context` returns selected formats under `document_numbering.series` and the current profile version as `document_numbering.revision`.

`allow_close_working_day: false` prevents that profile from closing the branch working day even when the user has the close-day permission. It does not prevent another allowed profile from closing it after all shifts and bills are resolved.

With `sale_document_number_on: "print_bill"`, `POST /sales/{id}/request-bill` assigns the number. With `"close_order"`, checkout assigns it. Checkout also assigns a missing number if no bill was printed. Creating/submitting/splitting an unpaid sale does not allocate a number. Cancel Print Bill and reprinting retain an existing number. Paid reversals get their own number. Authorized offline imports apply the same event rules and preserve previously reserved claim formatting.

`POST /document-number-ranges` allocates from the selected profile series (8 working-day, 16 cashier-shift or 256 sale numbers). Send `kind`, `business_date`, a stable `request_id`, and `revision` from context. Replaying the same request returns the original range, including after a settings change. Reserved claims remain valid for the original register/branch/kind/period and format. Issuance and the counter update commit atomically with the sale/day/shift and idempotency record. A failed command does not consume a number.

The old `/api/admin/branches/{id}/settings` numbering endpoint and Branch settings navigation are retired. Migration preserves existing formats, issued numbers and reserved ranges, and assigns migrated series to active and pending POS profile configurations. Order series may be configured, but QR `orders.order_number` behavior is unchanged in this release. No POS app changes are included.

## Sign in and start a register

All routes in this section and below use `/api/integrations/pos/v1`.

1. Send `POST /auth/login` with `business_slug`, `email`, `auth_version`, and `password_proof`. The discovery token is valid for 15 minutes.
2. Send `GET /profiles` with the discovery token (or a valid existing profile token). Owners and managers can select active profiles in their business. Other staff need a profile grant.
3. Send `POST /sessions` with the discovery token and `{"profile_id":"..."}`. Use the returned profile token for register requests. It expires after 12 hours.
4. Call `GET /context` to read the selected profile, effective settings, operator, business currency, local date, current working day, and current shift. Read tax modes from `profile.config.tax_rules`. Call `DELETE /sessions/current` to revoke the bearer token used for that request.

To switch profiles while signed in, refresh `GET /profiles`, then call `POST /sessions` with the selected ID and the current password-authorized profile token. Only profiles in the same branch can be selected this way, and source and destination grants are rechecked. The new session cannot outlive the source session. A device-renewed token returns `PASSWORD_SESSION_REQUIRED`; authenticate the current user again to obtain a discovery token. Keep old profile credentials for queued sync, preserve drafts per profile, and reload context, catalog, tables, permissions, and the destination profile's local draft before rendering its screen. Paired tills remain bound to their store profile.


Bill void permissions are separate in **Users → POS permissions → Bill corrections**:

- **Allow void unclosed bill** uses the existing `allow_void_bill` key and authorizes `POST /sales/{id}/cancel` for an unpaid open, submitted or bill-requested bill.
- **Allow void closed bill** uses `allow_void_closed_bill` and authorizes `POST /sales/{id}/reverse` for an original paid bill. It does not grant unclosed-bill cancellation.

The paid reversal retains the original sale and payment records and creates the existing linked reversal. Neither grant implies the other or follows `allow_edit_closed_bill`. Owners always have both. Staff and managers need the specific permission enabled; existing users without `allow_void_closed_bill` receive false. Their existing `allow_void_bill` choices remain unchanged. Admin reads and `GET /context` expose both booleans, changes apply to existing sessions, and older Admin writes that omit the new flag preserve it. Online actions and offline store imports enforce the same checks, including the transaction-time permission guard. This update changes Admin Control and the API only; POS application code is unchanged.

`operator.permissions.allow_change_tax_rule` is the boolean **Allow Change Tax Rule** setting managed under Users in Admin Control. It defaults to `false` for staff and managers unless explicitly enabled; owners always receive `true`. Changes appear on the next `GET /context`, including for existing POS sessions. Older Admin Control clients that omit this flag preserve the stored choice.

`GET /context` returns one entry per payment type and currency in `profile.config.payment_types`. The `payment_type` field is the configured name. The `allow_cash_float` flag is always a boolean. A payment type that accepts USD and KHR appears twice with the same ID. The response follows the order saved in the profile.

```json
[
  { "id": "cash-usd-id", "payment_type": "Cash USD", "currency": "USD", "allow_cash_float": true },
  { "id": "cash-khr-id", "payment_type": "Cash KHR", "currency": "KHR", "allow_cash_float": true },
  { "id": "qr-id", "payment_type": "ABA QR", "currency": "USD", "allow_cash_float": false }
]
```

Both tokens use `Authorization: Bearer <token>`. Send the exact auth version `client-pbkdf2-sha256-v1`. Derive the password proof with PBKDF2-HMAC-SHA256, 120,000 iterations, and a 32-byte output encoded as lowercase hexadecimal. The UTF-8 salt is `angkor-emenu:client-pbkdf2-sha256-v1:<normalized-email>`, with the email trimmed and lowercased. The [Node smoke example](examples/pos-api-smoke.mjs) includes the derivation. Treat the proof and both tokens as credentials and keep them out of logs.

Browser deployments can set `POS_ALLOWED_ORIGINS` on the Worker to a comma-separated list of exact app origins. Native and server clients can use the bearer API directly. Profile grants and membership are checked on every operating request, including requests made with an already-issued token.

### Staff username sign-in

When `GET /context` reports `capabilities.staff_usernames`, staff can read and edit their own POS username. Owners and managers can manage eligible staff for the active profile. `GET /staff` returns the permitted accounts using the signed-in user's profile token. Use `PUT /staff/{user_id}/username` with an `Idempotency-Key` and `{"username":"front-till"}` to assign a username. Send `{"username":null}` to remove it. Usernames are business-wide and case-insensitive. Use 2–40 ASCII letters, digits, dots, hyphens or underscores, starting with a letter or digit. A duplicate returns `409 POS_USERNAME_TAKEN`.

On a register activated by the owner, use a saved owner or manager profile token to send `POST /auth/resolve-username` with `{"username":"front-till"}`. This resolves the staff account email for the active profile. An unknown username or missing profile grant returns `404`. Derive the proof on the device from the returned email and staff password. Send the email, username, and proof to `POST /auth/login`, then start a session and enroll the staff PIN. The PIN is local to the till.

### Renew an enrolled device

When `GET /context` reports `capabilities.device_sessions`, an installed register can renew its operator session without keeping the password.

1. Generate an Ed25519 key pair for the installation and protect the private key in the OS credential store. Call `POST /devices` using the profile bearer from a password sign-in. Send a stable `device_id`, a `device_name`, and the 32 raw public key bytes as lowercase hexadecimal in `public_key`. Save the returned `id` for this operator and profile.
2. To renew, generate a fresh random 32-byte nonce and encode it as lowercase hexadecimal. Set `issued_at` to the current Unix time in seconds. Sign these four lines as UTF-8 with LF separators and no trailing newline.

   ```text
   emenu.pos.device-session.v1
   <credential_id>
   <issued_at>
   <nonce>
   ```

3. Call `POST /auth/device-session` with `credential_id`, `issued_at`, `nonce`, and the 64-byte `signature` in lowercase hexadecimal. The Worker issues a 12-hour profile bearer for the enrolled operator. If the renewal response is lost, sign a fresh proof. The signed request is accepted once and has a two-minute clock tolerance.

Use `GET /devices` to list credential IDs. Owners and managers can revoke any credential for the selected profile with `DELETE /devices/{credential_id}`. Other staff can revoke their own. Revocation invalidates bound tokens, and removing a staff profile grant also revokes that staff member's credentials for the profile. Renewed tokens cannot enroll new keys. After access is restored, enroll again with a password sign-in.

A `409 DEVICE_PROOF_EXPIRED` response means the register clock differs from Worker time. Correct the clock before signing again. A `403 PASSWORD_SESSION_REQUIRED` response means key enrollment needs a profile token from a password sign-in.

## Assign a store register for offline operations

When `capabilities.store_operations` is available, an owner can assign a branch to an enrolled device with `POST /store-authority` and an empty JSON object. The branch needs to have closed days and shifts and resolved unpaid bills. The response gives an `epoch`, `timezone`, and `last_sequence`. Retry a lost claim response on the same device. `GET /store-authority` returns the branch’s assignment and whether the signed-in device holds it.

While assigned, the branch accepts operating writes through `POST /store-operations` from the designated device. Existing profile reads and committed idempotent replies remain available. Enroll the same installation key and `device_id` for each operator and profile used by the store register. Upload each event with the device session for the profile and operator that recorded it. Events for different profiles share the same sequence. The working day belongs to the branch. Shifts, sales and drawer counts belong to their respective profiles.

Save the event and its local business operation in one transaction. Send events in sequence starting at 1. Use a stable `Idempotency-Key` per event, an original UTC `occurred_at` timestamp, and the flags `working_day_enabled` and `cashier_shift_enabled` under `settings`. Each event includes its `epoch`, `sequence`, `kind`, `resource_id`, and `payload`. Include `profile_id` on new events so the Worker can reject an upload using a different profile session. Existing journal entries can replay with their original payload.

| Kind | Resource ID | Payload |
| --- | --- | --- |
| `open_day` | Local working day ID | Empty object |
| `close_day` | Working day ID | Empty object |
| `open_shift` | Local shift ID | `opening_cash` and the saved `payment_types` |
| `cash_movement` | Local cash movement ID | Cash movement fields and `shift_id` |
| `close_shift` | Shift ID | `activity_revision` and counts with `expected_minor` and `declared_minor` |
| `checkout` | Local sale ID | Saved operating context, priced lines, payment types, tenders, customer, table, tax and receipt snapshots |
| `submit_sale` | Local sale ID | Saved operating context, priced lines, customer, table, tax and receipt snapshots |
| `cancel_sale` | Submitted sale ID | Cancellation reason |
| `reversal` | Local reversal sale ID | `original_sale_id`, `reason`, `expected_context`, and the original `expected_total_minor` |

The server validates the device, event sequence, operating context, sale arithmetic, and reconciliation. It records the operation and advances the sequence in the same transaction. A checkout import creates or settles the sale and adds its payment rows together. Replaying an identical event returns its saved reply. `STORE_SEQUENCE_CHANGED` means an earlier event is missing or an event ID differs from the recorded one. Retain the journal and resolve the first rejected event before advancing.

When `capabilities.store_recovery` is available, the owner can approve a queued entry after the original operator loses device or profile access. Call `POST /store-operations/recover` with the owner's device session on the designated register. Use the original `Idempotency-Key` and send `profile_id`, `operator_id`, `reason`, and `operation`, which is the complete original envelope. The approving session can use any active profile in the same branch. The Worker checks the register's enrolled public key and the original operator's enrollment history. If the operator can still sync, it returns `409 STORE_OPERATOR_ACTIVE`. If no enrollment record is available, it returns `409 STORE_OPERATOR_UNKNOWN`.

The original operator, receipt, and operating time stay with the entry. The server records who approved it and why in the same transaction as the operation and sequence advance. If the entry was already committed, recovery returns its saved acknowledgment. Owners and managers can page through new approvals with `GET /store-operations/recoveries` for the selected branch.

To release an assignment, close operating activity and drain the register’s journal. On the designated device, call `DELETE /store-authority` with the original `epoch` and acknowledged `last_sequence`. The owner of the replacement register can then claim the idle branch.

## Run a register

`GET /context` includes the branch’s `pos_feature_setting` with boolean `booking`, `online_order`, `customer_display`, and `manage` keys. Each defaults to enabled. Super Control manages these switches under **Branches → POS features**. Existing plan, register profile, and staff permissions also apply. A disabled POS feature returns `POS_FEATURE_DISABLED` (HTTP 403) on its native POS endpoints.

1. If the profile uses working days, a manager opens one with `POST /working-days` and an empty JSON object. Each branch shares one open day across its profiles. The API captures its business date and time zone at opening. For example, a day opened on November 12 in Phnom Penh keeps November 12 for sales completed after local midnight, until the manager closes it. Profiles with working days disabled use the local date at checkout.
2. If the profile uses cashier shifts, open one with `POST /cashier-shifts`. Supply optional `opening_cash` entries with `payment_type_id`, `currency`, and `amount_minor` for methods that allow cash floats. Omitted opening balances start at zero. Each profile has one open shift at a time.
3. Load `GET /catalog`, `GET /tables`, and `GET /customers`. The table list shows the open sale ID for this profile, if any. Another profile can have its own bill at the same physical table. A table also includes a nullable `booking` summary with `id`, `status`, `arrivalDate`, `arrivalTime`, `guestName`, `pax`, and `releaseAt`. The summary covers confirmed arrivals awaiting check-in for the branch’s local date and eligible holds around the date boundary. After check-in, open bills determine the table’s occupancy. It is available on primary and additional tables, including when they have pending bills. Use `page` and `page_size` on paginated routes and follow `has_more`. The catalog page size applies to products. Each page includes the eligible menu or category hierarchy.

For a menu-based profile, send `GET /catalog?menu_id=<menu-or-submenu-id>&page=1&page_size=100` to read one menu and all of its descendants. `nodes` includes the chosen menu with `parent_id: null` and its subtree on each page. `products` includes products assigned anywhere under that menu, including directly to it, and `menu_ids` contains only assignments within that subtree. Omit `menu_id` to load the full profile catalog, or use `profile.config.default_menu_id` from `GET /context` to open the default menu. A menu outside the active profile scope returns `404`. Category-based profiles return `400` if you pass `menu_id`.

Catalog browse pages, customer lists and customer-group lists return a page-specific `ETag`. A register that already holds every page can send the first page's ETag in `If-None-Match` on the same authenticated request. A `304` revalidates the complete download when every saved page shared the same revision. Compare `X-Catalog-Revision` for products and `X-Directory-Revision` for customers or groups. If a revision changes between pages, start again at page one. Older Workers without these headers support ordinary pagination.

Each catalog product includes the boolean fields `allow_discount`, `allow_change_price`, `is_open_product`, and `allow_free`. Configure them in the product editor's **POS Option** tab. Discount, price changes, and free items default to enabled. Open product defaults to disabled. These fields require migration `0090_product_pos_options.sql` and the updated Worker.

Catalog products also include `allow_append_quantity` (default `true`), `is_open_quantity` (default `false`), and `is_open_price` (default `false`), configured independently in the same tab. These additional fields require migration `0109_product_quantity_price_options.sql`. They are product metadata exposed by the catalog API; this update does not change POS app behavior or sale/order processing.

**Allow sale** is configured in the product editor's **POS Options** tab. Migration `0174_product_allow_sale.sql` adds `products.allow_sale`, defaulting to `1` for existing and new products. Admin product create/update requests and catalog responses use `allowSale` (boolean or `0`/`1`). POS catalog and management list responses expose boolean `allow_sale`; management detail returns the stored numeric flag. Native management create and the detail `pos` section accept `allow_sale`. Omitted values default to enabled on creation and preserve the current value on update, including requests from older clients. The POS Sell catalog includes only products with Allow sale enabled and Active status, regardless of eMenu publication.

Product **Status** is an independent Active/Inactive selector in the product editor's **Details** tab. Migration `0175_product_active_status.sql` adds `products.is_active`, defaulting to `1` for existing and new products. Admin product create/update and catalog responses use `isActive` (boolean or `0`/`1`); native management create/basic updates use `is_active` (detail updates accept a boolean). Management lists retain inactive products and accept `is_active=0` or `1`; register catalog responses expose boolean `is_active` and require both Active status and Allow sale. Inactive products are also excluded from public menus, new order quotes, and booking product selection. This does not clear QR publishing (`isAvailable`/`is_available`) or remove saved sales. Omitted status is preserved on updates, including legacy POS sync; sync accepts optional `isActive`.

The product editor also provides **Allow send to kitchen order** (default off). When enabled, select at least one KOT Printer. Admin product requests use `allowSendToKitchen` and `printerIds`; omitting both preserves saved routing, while disabling clears the links. Links are stored in the tenant-scoped `product_printers` table, not JSON on `products`. The catalog returns `allow_send_to_kitchen` and `printers` (each with `id`, `printer_name`, `group_item_by`), or an empty printer array when disabled. Receipt Printers and another business's printers cannot be assigned. Assigned printers must be unlinked before deletion or changing to Receipt type. This requires migration `0110_product_kitchen_printers.sql` and does not add POS app printing behavior.

From **Selling → Printers**, **Assign products** is available for KOT and Label printers. Select products across pages and category filters, or select multiple categories (including descendants). Admin Control uses `GET /api/admin/pos/printers/{id}/products` with optional `category_id`, `query`, `page`, `page_size`, and `POST` to the same URL with `product_ids` and/or `category_ids`. All IDs must belong to the current business. The write atomically enables kitchen orders and adds links with `ON CONFLICT(business_id,product_id,printer_id) DO NOTHING`; it preserves other printer links. Overlapping selections and retries cannot duplicate links. The response reports `matched`, `added`, and `already_assigned`. Category selection applies to existing products at assignment time.

4. Send `POST /sales` with one or more lines. Each line has a `product_id` and `quantity`, plus a `portion_id` or `modifier_ids` when applicable. Supply a `table_id` when using a table and a `customer_id` to override the profile default. The response is the server-priced bill with a revision, line snapshots, and receipt configuration.
5. Use `PATCH /sales/{id}` with the current `revision` to edit a bill. Supplying `lines` replaces and reprices the entire set. Omit `lines` to keep the saved quote while changing fields such as the note or table. To cancel an unpaid bill, send `POST /sales/{id}/cancel` with `revision` and `reason`.
6. Send `POST /sales/{id}/checkout` with the saved `revision`, `expected_total_minor`, and all payments. Use the returned sale and its `receipt` object to print the configured number of copies. Store the sale ID and track printing separately so an HTTP retry does not print another copy.

`GET /sales` accepts `status`, `business_date`, `table_id`, `shift_id`, and `working_day_id` filters. Use `GET /sales/{id}` for saved lines, payments, and receipt data. IDs and the optional customer and table labels are historical snapshots. UTC timestamps use ISO 8601 and business dates use `YYYY-MM-DD`.

When `capabilities.submit_orders` is available, send `POST /sales/{id}/submit` with a stable register-generated sale ID and the same bill fields as `POST /sales`. The unpaid sale and its lines have status `submitted`. Use a new idempotency key to update the submitted order and reuse the same sale ID at checkout or cancellation.

With `capabilities.order_line_history`, send a stable `line_key` for each item and a shared `order_session` and UTC `ordered_at` for items submitted together. The server records the authenticated operator. Resubmitting the bill with an earlier submitted line omitted moves that row into `voided_lines`. Active `lines` and bill totals exclude voided items. Adding the same product in a later session requires a new line key.

With `capabilities.order_line_void_reasons`, send removed quantities in `voided_lines` with their `source_line_key`, `line_key`, `quantity`, `void_reason`, and any allocated `discount_minor`. A partial deletion uses a fresh line key for the voided units and retains the original key on the remaining units. A full deletion uses the original key for the void. Saved reasons for reuse are local to the register.

For POS Sales history, use `GET /sales?history=active` with pagination. It returns `history_scope` with the profile, period kind, period ID, and opening time, plus `item_quantity` on each row. It includes profile bills that are still open, paid sales posted in the active period, and bills cancelled during that period. The period is the current shift, open working day, or current business date, according to the profile settings. When a required period is closed, the scope is null and the list is empty. Use this mode without the other sales filters.

When `GET /context` reports `capabilities.sale_context_guard`, clients can send `expected_context` when creating, editing, or checking out a bill. Include the original `business_date`, `working_day_id`, and `shift_id`. Use JSON null for a disabled day or shift. The server rejects a changed context with `409 SALE_CONTEXT_CHANGED`. A retry with the original idempotency key can still replay an operation that already committed.

## Amounts and settlement

Money uses integer POS units. USD uses cents and KHR uses whole riel. A sale stores the primary business currency and its exchange rate. The rate is the secondary currency’s major units per primary major unit. For example, when USD is primary and the rate is `"4000"`, USD 5.00 is KHR 20,000. eMenu nets payments in each currency, converts the total secondary amount once, and rounds half up to the nearest primary POS unit.

Tax is disabled, inclusive, or exclusive. The optional `discount_minor` on each bill line is an amount against its pretax subtotal in the sale's currency units (USD cents or whole KHR). You can discount up to the line subtotal. The selected tax rule controls whether each level uses the discounted base and which earlier taxes it includes. Inclusive prices are split into pretax subtotal and tax, with cumulative rounding so the parts match the listed price before discounts. Exclusive tax is rounded at each level.

When `/context` advertises `capabilities.cart_line_edits`, a line can include a nonnegative `base_price_override_minor` in its currency units. It replaces the product or portion price before modifier prices are added. `is_free: true` makes the whole line free, including the modifiers, and requires a zero line discount. The override, free status, and optional `note` (up to 500 characters) are returned with the saved line. Omit the override to use the catalog price. A zero-total sale can settle with an empty `payments` array.

The sale and every line return `discount_minor`, `tax_1_amount`, `tax_2_amount`, `tax_3_amount`, `total_tax_amount`, and `total_amount` in the same integer currency units. `total_tax_amount` is the sum of the three levels. `total_amount` is `subtotal_minor - discount_minor + total_tax_amount`. The existing `tax_minor` and `total_minor` carry the same totals. The sale sums its line amounts, and a reversal negates them. Sale detail includes the saved `tax_rule` snapshot, which an offline store can also supply with its checkout payload.

Here is a checkout for a USD 10.00 bill at a rate of 4,000 riel per dollar. Cash tender of USD 6.00 with USD 1.00 change leaves USD 5.00. A KHR 20,000 QR payment covers the rest.

```json
{
  "revision": 1,
  "expected_total_minor": 1000,
  "payments": [
    { "payment_type_id": "cash-id", "currency": "USD", "amount_minor": 600 },
    {
      "payment_type_id": "cash-id",
      "currency": "USD",
      "entry_type": "change",
      "amount_minor": 100
    },
    {
      "payment_type_id": "qr-id",
      "currency": "KHR",
      "amount_minor": 20000,
      "reference": "processor-123"
    }
  ]
}
```

Send positive input amounts for tender and change. Change is returned as a negative entry and can only use a currency tendered in cash on that sale. The resulting payments must exactly match the saved total in primary units. Use an accepted primary-currency tender for any remainder when the secondary amount cannot represent the total. A zero-value bill can check out with an empty payments array. Send processor references only after the corresponding external payments succeed. The reference field accepts a transaction ID.

An operator with `allow_void_closed_bill` can send `POST /sales/{id}/reverse` with a `reason` to record a full refund or correction. The API creates one linked reversal sale with inverse totals and payment entries. It posts the reversal to the current day and shift where enabled. The original sale and receipt are retained, and sale detail links to the reversal. When `capabilities.reversal_context_guard` is available, supply `expected_context` and the original `expected_total_minor` to confirm the displayed operating context and receipt. Both fields are required for an offline reversal import. An identical retry returns the saved result. A separate request for an already reversed sale receives `SALE_ALREADY_REVERSED`.

## Cash and closing

- Set `allow_cash_float` on a profile’s payment type to allow or disallow opening balances and cash movements for that method. An explicit `true` enables cashier shifts. Older configurations that omit the field allow floats for cash methods when shifts are enabled.
- Send `POST /cashier-shifts/{id}/cash-floats` with `kind` of `cash_in` or `cash_out`, `payment_type_id`, `currency`, `amount_minor`, and `reason`. The shift uses the payment settings saved when it opened. Use the same path with `GET` to read the opening balances and recorded movements.
- Read `GET /cashier-shifts/{id}/reconciliation` for the payment rows and their activity revision. Open-shift expected amounts are returned to managers and owners. Completed reconciliations include expected, declared, and variance amounts. Totals include opening cash, movements, payments, and reversals. When a cash payment type changes, historical cash reversals use the current drawer for that currency where available.
- Send the declarations and activity revision to `POST /cashier-shifts/{id}/reconciliation` to review opening float, net sale payments (including change and reversals), cash in, cash out, expected, counted, and variance in each payment type’s own currency. Cashiers enter their count before seeing the breakdown. If activity changed, reload the preview and verify the entries again.
- The preview and review return `pending_bill_ids` for unpaid bills on the active register, including carryovers. When this list is nonempty, ask the operator to acknowledge it and send those IDs in `acknowledged_pending_bill_ids` on close. A newly opened bill requires another review.
- Send `POST /cashier-shifts/{id}/close` with the preview’s `activity_revision` and a `counts` array containing one `payment_type_id`, `currency`, and `declared_minor` for each preview row. Send actual counts and settlement totals. Declared cash is zero or positive. Noncash settlement totals can be negative after reversals. The closed shift stores expected and declared amounts and variance as declared minus expected.
- If the close returns a conflict, reload the reconciliation and verify the count before resubmitting. Open bills can carry into a later shift on the same profile. A manager can close the working day using `POST /working-days/{id}/close` with an empty JSON object once all linked shifts and open bills are resolved.
- Read `GET /cashier-shifts/{id}/summary` for shift sales, tenders, and cash activity. Managers can request `scope=branch` for a completed shift in their branch. The history list at `GET /cashier-shifts?closed=true` accepts `business_date`. Manager branch history also accepts `profile_id` and `opened_by`.
- Managers use `GET /working-days/{id}/summary` to see day totals and closing blockers. `POST /cashier-shifts/{id}/reopen` accepts a reason and reopens only the latest eligible shift on the profile. Reopening archives the previous reconciliation in the back-office shift audit. A linked working day must still be open.
- After an ambiguous write, `GET /commands/{idempotency-key}` returns the saved result for the original operator and profile. A missing result can be retried using the same request and key.
- Apply migration `0079_pos_shift_management.sql` and update the Worker before rolling out this register version. The Worker advertises `capabilities.shift_management` when it accepts the new store operations.

If cashier shifts are disabled, the profile can still accept cash and other payments. Cash movements and closing counts are associated with cashier shifts.

## Retries and errors

Send `Content-Type: application/json` and an `Idempotency-Key` on every register write that opens, edits, posts, cancels, reverses, or closes operating activity. Use a new key per intended action. A UUID works. Persist the key and payload before sending a payment recording or another write. After a timeout or transient `5xx`, repeat the same method, path, and body with the same key on the same profile and operator account. A committed replay returns its original status and body, including after a new POS sign-in.

Errors use `{"error":"message","code":"MACHINE_CODE"}`. An unexpected server error includes a `request_id` for support.

| HTTP status         | Client action                                                                                              |
| ------------------- | ---------------------------------------------------------------------------------------------------------- |
| `400`, `413`, `415` | Check the body, IDs, amount, request size, or media type                                                   |
| `401`               | Sign in again or check the credentials                                                                     |
| `402`               | Check subscription status. Authorized reads and closure or cancellation of existing activity are available |
| `403`               | Select a profile, use the appropriate token, or verify the operator’s grant or role                        |
| `404`               | Refresh the resource list for the active profile or branch                                                 |
| `409`               | Inspect `code` and refresh the relevant bill, profile, day, shift, or reconciliation                       |
| `429`               | Wait until the login rate-limit window ends                                                                |

Examples of business conflicts include `WORKING_DAY_REQUIRED`, `CASHIER_SHIFT_REQUIRED`, `TABLE_OCCUPIED`, `BILL_CHANGED`, `PAYMENT_TOTAL_MISMATCH`, `WORKING_DAY_HAS_ACTIVITY`, and `RECONCILIATION_CHANGED`. `IDEMPOTENCY_CONFLICT` means a committed key already belongs to a different request. Use a new key for a corrected action after resolving a business conflict.

## Runnable smoke test

Use a dedicated test branch. Set up a profile with working days and shifts enabled, cash and QR in the business currency, and an eligible product. Use an owner or manager account. Set these environment variables in PowerShell and run the first phase.

```powershell
$env:POS_API_BASE = 'http://localhost:8787'
$env:POS_BUSINESS_SLUG = 'test-business'
$env:POS_EMAIL = 'owner@example.test'
$posPassword = Read-Host 'POS test password' -AsSecureString
$env:POS_PASSWORD = [System.Net.NetworkCredential]::new('', $posPassword).Password
$env:POS_PROFILE_ID = 'replace-with-profile-id'
$env:POS_PRODUCT_ID = 'replace-with-product-id'
$env:POS_RUN_ID = [guid]::NewGuid().ToString()
node docs/examples/pos-api-smoke.mjs open
```

If the profile requires a table, set `POS_TABLE_ID`. Set `POS_PORTION_ID` if the chosen product requires a portion, and choose a product that can be sold without required modifiers. Save the three IDs from the command output. After midnight in the business time zone, run the second phase with the same run ID. For a same-day local smoke test, set `POS_DEMO_SAME_DAY=1`.

```powershell
$env:POS_WORKING_DAY_ID = 'replace-with-output-id'
$env:POS_SHIFT_ID = 'replace-with-output-id'
$env:POS_SALE_ID = 'replace-with-output-id'
$env:POS_DEMO_QR_REFERENCE = 'simulated-qr-transaction'
node docs/examples/pos-api-smoke.mjs settle
Remove-Item Env:POS_PASSWORD
```

The second phase records simulated split cash and QR payments, renders the receipt to stdout, and closes the shift with simulated declared amounts before closing the working day. For the two-profile staging check, sign in on a second profile at the branch while the first day is open. Confirm both profiles see the same working day and have independent shifts, bills, and counts. Resolve the second profile’s activity before the manager closes the day.

Apply the additive D1 migration before deploying the Worker candidate. Run the staging flow against a separate staging Worker and D1 database, then follow the [existing production rollout](production-deployment.md#6-staged-rollout-for-active-businesses) for pilot provisioning.


### POS receipt printer assignments

`GET /api/integrations/pos/v1/printers` requires an authorized profile session. It returns `{printers: [{id, printer_name, printer_type, group_item_by}], has_more: false}` for the session's business; callers cannot override the business. `GET /context` includes the same `printers` directory for offline use. Apply the existing printer-directory/type migrations (0107 and 0108) before deploying this API.

In **Settings → POS receipt settings**, the register previews its built-in Classic thermal receipt. Owners and managers save it with `PUT /api/integrations/pos/v1/settings/pos-receipt`. The request contains `template_id` (`pos_receipt`), `paper_mm` (58 or 80), `header_font` (`noto_khmer` or `kh_muol`), `heading` (up to 100 characters), `footer` (up to 160), and the integer fields `request_bill_copies` and `close_sale_copies` (1–10). Optional header fields are `business_name_km` and `business_name_en` (100 characters each), `khmer_size_pt` (8–30, null for automatic), `show_logo` (boolean), `logo_position` (top or left), `logo_width_mm` and `logo_height_mm` (independent maximum dimensions, integers 1–60, null for the paper default of 11 mm on 58 mm or 14 mm on 80 mm), `address` (300 characters), `phone` (80), and `vatin` (64). The optional `draft_title` and `paid_title` customize the two document titles (up to 100 graphemes each). Requested bills default to `ពង្រាង · DRAFT`. Both titles use `title_font` (`noto_khmer`, `battambang`, or `kh_muol`) and `title_size_pt` (6–30, null for automatic). Set `bill_info.equal_label_widths` to true to left-align inline values at a shared position within each column. Stacked cells keep their own alignment. The optional `bill_info.cells` is a rectangular grid of 1–8 rows and 1–3 columns. Optional `bill_info.column_widths` stores three integer weights (10–60, default 30 each), one per possible column. Only visible columns share the available width. Each entry is null (empty) or a field with a literal label, independent `label_align` and `value_align` (left, center, right), a `stacked` flag, and a field-compatible `format`. The `timeIn` field shows the recorded order creation time. The `timeOut` field appears only after payment closes the bill and uses the recorded settlement time. Both default to 24-hour time and accept the same date and time formats as `date`. Date formats use the business timezone. Amount formats use the bill currency and configured precision. Omitting the grid preserves the saved grid. The optional `items` object holds relative column `widths` (integers 5–60 keyed by `number`, `description`, `quantity`, `price`, `discount`, or `amount`), `hidden_columns` (a list drawn from `number` and `discount`), and `hidden_details` (a list drawn from `code`, `modifiers`, `note`, and `free`). Optional `items.titles` maps the same column keys to custom header text (up to 40 graphemes per title). Omitted keys retain their saved titles and an empty string restores the paper default. Product table styling uses the booleans `header_background` (default false), `header_border_top` and `header_border_bottom` (both default true). The independent `header_font` and `item_font` accept `noto_khmer` (default), `battambang`, or `kh_muol`. Each of `header_size_pt` and `item_size_pt` accepts an integer from 6 to 18, or null to restore automatic sizing for the paper width. Widths are normalized across visible columns. Empty lists show all options. Omitted header and item preferences are preserved on update. `summary_margin_percent` indents summary rows by 0?50% of printable width. `show_bill_note` prints a nonempty order note below the summary. Receipt images now use server media URLs. Upload with `POST /api/integrations/pos/v1/settings/pos-receipt/images` using multipart fields `kind` (`logo` or `bank_qr`) and `file` (PNG, up to 160 KiB). Logos are limited to 192 × 192 pixels; bank QR images to 512 × 512 pixels. The multipart request limit is 192 KiB. Owner/manager authorization and an active POS profile session are required; read-only subscriptions cannot upload. The response is `{ "id": "rimg_...", "url": "https://api.example/media/rimg_...", "width": 192, "height": 192, "bytes": 12345, "kind": "logo" }`. Uploading identical bytes for the same business reuses the same media ID. Different businesses get separate media IDs. Cloudflare stores bytes in R2 and ownership/metadata in the existing `media` table.

Save `logo_url` and `bank_qr_url` in the receipt settings PUT, including individual entries in `variants`. The server accepts only valid, owned uploaded PNG media references, validates dimensions and availability, and stores canonical `/media/{id}` paths. Returned settings resolve these paths to absolute URLs using the current API origin. Public image GETs use the existing `/media/{id}` route; do not send base64 or data URLs in the URL fields. Omit an image field to retain it; send null to clear it. Clearing `logo_url` restores the business logo fallback (`profile.config.receipt_logo_url`), while clearing `bank_qr_url` removes that image. Printed sizes still use the existing `logo_width_mm`, `logo_height_mm`, `bank_qr_width_mm`, and `bank_qr_height_mm` settings. `GET /api/integrations/pos/v1/settings/pos-receipt` returns `{ pos_receipt: ... }` (null when unset). `GET /context` continues to return settings under `profile.config.pos_receipt`.

Legacy `logo_png` and `bank_qr_png` remain accepted on PUT temporarily. The server uploads their bytes, deduplicates them, removes the base64 fields, and returns URL fields. Supplying a non-null URL and a non-null legacy PNG for the same image is rejected. New clients should always upload first and then save URLs. URL saves and legacy conversion retain omitted receipt preferences and templates. Saving still checks `expected_variants_version` and now also protects the loaded profile version while image storage is in progress; refresh and retry on 409.

Existing embedded settings can be converted explicitly with `POST /api/integrations/pos/v1/settings/pos-receipt/migrate-images`, or the Admin owner/manager endpoint `POST /api/admin/pos/profiles/{id}/receipt-images/migrate`. These convert active and pending settings, including variants, while retaining all other preferences. They are idempotent and return `{ profile_id, migrated }`. Invalid images or concurrent profile changes do not overwrite settings. For local bulk conversion, run `node scripts/migrate-local-receipt-images.mjs --local` to inspect and add `--apply` to upload into local R2 and update local D1. This script has no remote mode.

Admin profile list/detail/write responses exclude `config.pos_receipt` and `pending_config.pos_receipt`; profile-edit requests also exclude the field. The API preserves the latest saved receipt settings when ordinary profile settings change. Receipt settings are managed through the dedicated POS receipt API. The ordinary Admin JSON limit remains 128,000 bytes. See `docs/pos-receipt-url-handoff.md` for the POS implementation prompt.

The POS Settings rail opens Printer settings. Each logical printer can map to multiple physical devices. These mappings are stored locally, scoped by API origin, business and POS profile, and never uploaded to Control. Request Bill, Close Sale and explicit receipt reprints use every assigned device under `Receipt Printer`; `KOT Printer` entries do not receive receipts. Duplicate device endpoints are sent once per bill. Template selection and event copy counts still apply. Each target is attempted independently; failed destinations are reported while the remaining targets continue. Automatic retries do not resend an already attempted spool job. Check the output before explicitly reprinting after a partial failure.

Discovery lists installed Windows printer queues (including USB, paired Bluetooth and network queues) and present serial ports for paired Bluetooth SPP/USB serial printers. Pair Bluetooth and install USB drivers in Windows first. LAN discovery probes one selected local IPv4 /24 at a time on TCP 9100, 9101 and 9102 without sending print data; a known address and custom raw ESC/POS port may also be added. IPP (631) and LPR (515) must use an installed Windows queue. Raw network/serial printers use raster ESC/POS, retaining shaped Khmer text. Per-device options include print-head width, DPI, margin and serial baud rate. Microsoft Print to PDF remains available as a Windows device; PDFs are saved in the application's receipt-printing folder.


### Delivery companies

Admin Control **Selling → Delivery companies** manages the shared directory in `businesses.selling_settings_json.delivery_companies`. No delivery-company table is created. Each entry has a stable `id`, `name`, optional `logo_media_id`, and `enabled`. Logos use the normal Admin Control media upload and must belong to the current business (JPG, PNG or WebP). Responses also include `logo_url`.

Owners/managers use `GET/POST /api/admin/pos/delivery-companies` and `GET/PATCH/DELETE /api/admin/pos/delivery-companies/{id}`. GET returns `delivery_companies` and a `revision` token. Include that revision in every mutation (including the DELETE JSON body). POST requires `name`; PATCH accepts `name`, `logo_media_id` (null removes the logo), and `enabled`. Each mutation returns the updated directory and revision, plus the changed `delivery_company` or `deleted: true`. Duplicate names, invalid/foreign logos, stale revisions, and cross-business IDs are rejected. Other selling JSON settings are preserved. A company used by a sale cannot be deleted; disable it instead. Change active and pending profile defaults before disabling or deleting their company.

POS profile General Info adds optional `config.default_delivery_company`, an enabled company ID from this business. Null means no default. Omitting it on a profile edit preserves the saved value. It follows the normal active/pending settings behavior. Profile options include `delivery_companies`. `GET /context` returns the full directory under `business.delivery_companies` and enabled choices under top-level `delivery_companies`.

`sales.delivery_company` stores the company ID, and sale/detail/list responses also expose `delivery_company_name`. On creation, submission, editing, checkout and offline import, a sale with effective `sale_type: "delivery"` must have a known company. An omitted value preserves the existing company first, then uses the active profile default. If neither is available, the API returns 400. An explicit null or empty value does not use the default and is invalid for Delivery. Switching to another sale type clears the field. A requested bill cannot change company until Cancel Print Bill. Splits and reversals keep the original company. Existing sales may retain a disabled company, and authorized offline imports may use a known disabled company for queued deliveries; new online selections require enabled companies. Historical rows are not rewritten and remain readable if their company was never recorded. A legacy Delivery sale needs a company before its next edit or checkout. This changes Admin Control/API only; POS application code is unchanged.


Label printers use `printer_type: "Label Printer"` and `group_item_by: "Quantity"` only. Admin Control selects and locks Quantity when this type is chosen. Printer creation/type changes default to Quantity when grouping is omitted; explicit None, Order or Line Item values are rejected. Database migration `0116_label_printer.sql` enforces the rule and preserves existing printers and KOT product links. Label printers appear in the business printer directory and context API. Product links support both KOT and Label printers after migration `0117_label_product_assignments.sql`. POS application code is unchanged.

Product editing supports separate `labelPrinterIds` (Label Printer IDs) and `printerIds` (KOT IDs). Label selections are optional, independent of `allowSendToKitchen`, and use the same tenant-scoped `product_printers` link table. Omitted selections preserve that route; an empty label list clears label links without touching kitchen links. The product catalog exposes labels under `label_printers` and kitchen tickets under `printers`, preserving existing kitchen behavior. Printer-option responses include `printer_type` for each choice.

### Revenue groups

**Menu → Revenue groups** manages the shared list in `businesses.selling_settings_json.revenue_groups`; no separate master table is created. Each entry has a stable `id`, `name` and `enabled`. The owner/manager CRUD endpoints are `GET/POST /api/admin/pos/revenue-groups` and `GET/PATCH/DELETE /api/admin/pos/revenue-groups/{id}`. Read the directory's `revision` and include it on writes to prevent overwriting concurrent business settings. Names are unique within a business, at least one group must remain active, and groups referenced by products or historical sale lines cannot be deleted. Disable them instead.

Product editors read `GET /api/admin/products/revenue-groups` using catalog access. New Admin product requests must include `revenueGroup` with an active group ID from the same business. An edit may preserve its current inactive group; omitting the field preserves the saved assignment. The Admin catalog returns `revenueGroup`, while the register catalog returns `revenue_group`. The Admin catalog accepts a `revenueGroup` query parameter, combined with category, search and status filters before pagination. It also returns `revenueGroups` for the filter choices, including inactive groups. Matching-ID requests use the same filter.

Catalog sync preserves the revenue group of existing products, including disabled groups. Newly synced products use the enabled **General** group, or the first enabled revenue group in the same business when General is disabled or removed. No group from another business is used.

Migration `0118_revenue_groups.sql` adds `products.revenue_group` and `sale_products.revenue_group`, seeds **General**, and backfills existing records. A new sale line automatically copies its tenant-owned product's group; callers cannot override it. Existing lines keep their group when the product is reclassified, including checkout, split, reversal and void copies. Offline imported lines receive their product's server-side group at import. This update changes Admin Control and the API only; no POS app changes are included.

## Secondary-currency cash settlement rounding

Migration `0126_currency_rounding.sql` must be applied before deploying the updated Worker. The Worker advertises `capabilities.currency_rounding`; updated store hosts advertise `store_currency_rounding`. Older clients continue with exact settlement, and old sales default to a zero adjustment.

An owner enables the profile policy at **Settings → Currency rounding**. GET/PUT `/api/integrations/pos/v1/settings/currency-rounding` require a profile-bound owner session. PUT takes `{enabled, version}`; concurrent edits return `SETTINGS_CHANGED`. The default is disabled. Other profile edits preserve the setting, including pending profile settings.

`currency_rounding_minor` is a signed settlement adjustment, separate from `split_rounding_minor`, invoice totals, taxes, discounts and tips. Rule `cash_secondary_v1` only permits all-cash tenders in the secondary currency, with no primary-currency, digital or change entries. Aggregate the secondary tender first; it must equal the exactly rounded conversion of `total_minor + tip_minor`. The adjustment must equal that tender converted back to primary minor units minus the invoice and tip. The server independently verifies both conditions. This is not a general underpayment tolerance or denomination-based cash rounding.

Example at 4,000 KHR/USD: invoice 417,950 KHR, tender 10,449 USD cents, adjustment +10 KHR, settlement 417,960 KHR, change zero. Invoice 417,970 KHR with the same tender records -10 KHR. The stored exchange rate and rule are retained for offline sync and reprints.

Checkout (including quick pay), store imports, acknowledgments, local/server receipts, sale history, public invoices, shift/day summaries, dashboard and exports expose the adjustment separately. Actual drawer counts use original-currency payments. Item revenue and tax calculations remain based on the invoice. Dashboard `conversion_rounding_minor` remains a separate reporting conversion reconciliation amount.

Reversals negate the original adjustment and payments even when the policy is subsequently disabled; `expected_currency_rounding_minor` guards the original amount. Reopening archives the paid snapshot and resets the active adjustment/rule; paying again evaluates the current policy.

Deploy the migration and Worker, rebuild the POS app, refresh designated hosts and paired tills, then enable the policy. Synchronize pending sales on all tills before disabling it. A queued rounded payment rejected by a disabled policy stays saved and unsynced for review; re-enable the policy to sync it, then disable it after all queues clear. No tender, invoice or adjustment is silently rewritten.


## POS Profile Telegram notification settings

The admin POS Profile editor stores a bot token, chat ID and independent sale/shift/working-day close flags in its existing JSON configuration. Sending is handled by the separate POS project. Read credentials only with a selected profile session through `GET /api/integrations/pos/v1/settings/telegram-notifications`; normal profile responses contain metadata only. See [configuration and POS handoff](pos-profile-telegram-notifications.md).
