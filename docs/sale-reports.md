# Selling reports

Selling → Reports lists Sale Summary, Sale Transaction, Hourly Sale Summary, Top Sale, Payment Type Breakdown Summary, and Void Sale in that order. Every report has its own route, API URL, options URL, and page permission. Enabling a report does not grant access to the other reports.

| Report | GET endpoint under `/api/admin/pos/reports/` | Rows |
| --- | --- | --- |
| Sale Summary | `sale-summary` | Selected grouping |
| Sale Transaction | `sale-transaction` | Closed bills, including signed reversal documents |
| Hourly Sale Summary | `hourly-sale-summary` | Closing hour, 00:00–23:00 in the business timezone |
| Top Sale | `top-sale` | Top products, categories or serve tables |
| Payment Type Breakdown Summary | `payment-type-breakdown` | Active payment types |
| Void Sale | `void-sale` | Cancelled bills and individual voided items |

Each endpoint has an `/options` subresource. Query filters, pagination, sorting and `output=print|export` follow [Sale Summary](sale-summary-report.md). Transaction, Hourly, Payment Type and Void use fixed dimensions; their returned `meta.group_by` identifies the actual dimension. Sorting is restricted to returned columns. Responses include `meta`, `columns`, full-result `summary`, daily `chart`, paged `rows`, `pagination`, and `sort`. Hourly, Top Sale, and Payment Type reports also return `chart_rows` and `chart_interval`; chart rows cover the complete result, independently of table paging.

Top Sale supports `group_by=product|category|table` and `top_limit=10|20|50|100` (default Product / Top 10). The desktop grouping chips and mobile selector share the existing one-second request debounce. Serve Table is offered only when the business has table records, and its query includes only sales assigned to tables. The server groups and sorts all matching sales, excludes unallocated bill-adjustment rows from ranking, then applies Top N before paging. Table, chart, print and Excel use the same ranked set; print/export repeat the applied `meta.top_limit` and grouping. KPIs retain the complete filtered scope; the table/export total is explicitly labeled **All matching sales**, and the ranking description explains that scope. Chart and print headings reflect the selected limit and dimension.

The shared `components/SaleReportPage.vue` composes the existing Frappe UI filters, KPIs, chart, table, fullscreen view, print options and Excel export. Each Vue route is a thin report entry point. State, requests and formatting stay in composables/services. Basic mobile filters and chart data use bottom sheets; Advanced Search uses a modal on every screen size. Display preferences are stored per report, user and business as `{report-kind}-view-v1:{businessId}:{userId}`. Sale Summary retains its existing storage key.

The Branch filter appears only when the report options contain more than one branch. This applies to the desktop filter card, mobile bottom sheet and Advanced Search across all six reports. With a single branch, the desktop filter row uses four columns for the date range, POS profile and customer.

The **… → Show / hide columns** submenu controls table columns, including the fullscreen table, without reloading report data. All columns are visible initially; at least one must remain visible. **Show all columns** restores the complete table. Column choices are saved immediately in the same scoped local-storage record and restored when the report reopens. Older preference records use all columns. Print column choices and Excel export remain independent of table visibility.

Sale Transaction bill references open the existing sale-detail dialog from either table view. Closing it returns focus to the selected bill, and related-bill links reuse the same dialog. Detail requests use the existing `/api/admin/pos/sales/{id}` endpoint and its permissions. The redundant per-row Bill count column is omitted from Sale Transaction, including print/export, while total bills remains in the KPI summary and available chart measures.

## Calculations

Sale Summary, Transaction, Hourly, Top Sale and Payment Type use only closed sales (`status='paid'` in storage), filtered by saved business date. Signed reversals reduce amounts and quantity without adding another bill or guest count. All calculations use saved currency rates and integer money. Revenue Group filters include only matching items after discount, tax and rounding allocation.

Hourly reports use `settled_at` converted to the business timezone. Empty hours remain visible. Legacy closed bills without a valid closing timestamp appear in an additional **Unknown** hour rather than being assigned an invented closing time. The date filter always refers to sale business date, even when the closing calendar day differs.

Payment Type reports use `active_sale_payments`, excluding payment history invalidated by reopening. Tender amounts less change appear as **Received less change**, negative reversal entries as **Refunds**, and their difference as **Net payments**. Payment entries exclude change; bill counts are distinct original bills per payment type and across the overall summary. Payment method filters select only that method's payments. When Revenue Group is selected, payments are allocated proportionally to matching item grand totals, since tenders have no item-level link. Mixed-currency conversion and allocation use cumulative rounding. A nonzero filtered amount on a zero-total bill fails explicitly because proportional allocation is undefined. Payment KPIs/columns use payment amounts and counts rather than sales tax or guest measures.

Void Sale includes cancelled bills and voided lines from any sale status. A cancelled bill's saved totals already exclude its voided lines, so the bill and those lines are separate events. Header discounts are retained on cancellation events; void events use the saved item discount/tax/total. Event reasons use the saved cancellation or void reason. Summary bills and guest covers count each affected sale once, even when it has multiple events. Row bill counts can therefore overlap. Dates are the original sale business dates, not inferred void timestamps; no void timestamp is currently stored per line.

The worker reads batches of 500 sales, enforces the existing 50,000-sale/3,660-day limits, verifies the sales revision fingerprint before returning, and limits full print/export snapshots to 10,000 rows. KPI totals and charts always reflect the entire filtered result, not just the current page. Printed footers and Excel formatting use the same shared pipeline as Sale Summary.

Validation: `npm run typecheck -w @menuflow/control`; focused report API tests in `tests/pos-api.test.mjs`; report presentation tests in `tests/sale-reports.test.mjs`; existing Sale Summary financial, chart, print, export and preference tests.
