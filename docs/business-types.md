# Business and branch classification

`businesses` and `branches` each store `business_type` and `business_type_group`
as non-null text. The group is derived from the selected type, and the API rejects
unknown types or a mismatched group. API responses use `businessType` and
`businessTypeGroup`.

The 22 allowed types and their groups live in [shared/businessTypes.ts](../shared/businessTypes.ts).
There is no table or KV catalogue for these options. Change that source and deploy
the applications/API to change the available options.

Only Super Admin Control can edit classification:

- Register business: choose the initial type.
- Business detail → Overview → Business classification: change the business type.
- Business detail → Branches → Add/Edit: choose a branch type.

The type selector groups its options by industry; the group field is read-only.
The first branch copies the business type at registration. Later branches default
to the business's current type. Editing an existing branch without sending a type
preserves its classification. Business type changes do not overwrite branch types.

Super API: `PATCH /api/super/businesses/:id/business-type` accepts
`{ businessType, businessTypeGroup? }`. Branch POST/PUT endpoints accept the same
fields. All writes use the existing authenticated Super Admin service and audit
log. Ordinary Admin business/branch endpoints reject classification fields.

`GET /api/integrations/pos/v1/context` exposes the stored classification under
`business.business_type`, `business.business_type_group`, `branch.business_type`,
and `branch.business_type_group`. The new `branch` object also includes `id` and
`name`, and always represents the selected POS profile's branch. A branch can have
a different type from its business. Values are read on each authenticated context
request, so existing sessions see Super Admin changes on their next context refresh.
This reuses the existing business/session and branch/profile queries.

Migration `0161_business_types.sql` defaults **every existing business and branch**
to `Restaurant` / `food_beverage` when applied, including on the remote database.
Apply this migration before deploying the updated API. Local migration has been
verified; this work does not apply remote migrations or deploy any application.
