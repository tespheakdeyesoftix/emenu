# Shared document tags

Tag definitions belong to one business and live in businesses.selling_settings_json.tags. Each tag has id, name (up to 80 characters), six-digit hex color and enabled. The Admin Control management page is Business → Tags; owners and managers can create, rename, recolor, disable and delete unused tags. Existing Business Information or Product Catalog plans include tag management, subject to module/page visibility.

Migration 0134_document_tags.sql adds one table: document_tags(business_id, table_name, document_id, tag_id, created_at), with a primary key on the first four fields and a reverse tag lookup index. Supported table_name values are products, pos_customers and sales. Database triggers reject cross-business references, unknown/disabled tags on new assignments, removal of referenced definitions and changes to tagged document identity. Deleting a document automatically removes its assignments. Disabling or renaming a tag preserves assignments; colors and labels reflect the current shared definition.

## API

- GET /api/admin/tags — tags and optimistic revision.
- POST /api/admin/tags — revision, name, color, enabled; returns the new tag and current definitions.
- PATCH /api/admin/tags/{id} — revision and changed fields.
- DELETE /api/admin/tags/{id} — revision; assigned tags return 409 and can be disabled instead.
- GET /api/admin/document-tags/{table_name}/{document_id} — tag_ids and hydrated tags.
- PUT /api/admin/document-tags/{table_name}/{document_id} — {"tag_ids":["tag_..."]}; an empty list clears assignments. Duplicate IDs are deduplicated. The limit is 50 tags per document and 500 definitions per business.

Assignment endpoints inherit the corresponding Product Catalog, Customers or Sales access. Customers and Sales require existing manager/POS access. Definitions can be read by document editors without permission to manage them. All queries use the authenticated business; body business_id cannot switch tenants. Subscription read-only rules apply to writes.

## Product integration

Admin product create/update accepts tagIds (or tag_ids). Omitted tags preserve assignments for older clients. Saving product changes and tag assignments is one database transaction. Existing disabled tags may be retained or removed but cannot be newly assigned. The admin catalog includes business tags, plus tagIds and hydrated tags per product. Product add/edit supports multiple selected colored chips with individual removal; catalog cards show the same chips.

The public menu and native POS app are unchanged. The generic assignment API is ready for later Customer/Sales tag UI. No production migration or deployment is performed by local implementation.
