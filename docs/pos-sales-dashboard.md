# POS sales dashboard

The Control application's `/selling` page is a read-only dashboard for owners and managers with the `sellingOverview` page enabled. It uses POS sale records, not online-menu analytics. Existing `/api/admin/pos/overview` consumers retain their original contract.

## Frontend structure

The feature lives in `apps/control/src/views/sale_dashboard/`:

- `SellingOverviewView.vue` contains the dashboard layout and component wiring.
- `component/` contains the chart-data panel, rankings, transactions and detail/review dialogs.
- `composables/useSalesDashboard.ts` owns page state, loading, filters, metrics, preferences, navigation and refresh cleanup.
- `composables/useDashboardSale.ts` and `useDashboardReview.ts` own dialog loading, pagination and request cleanup.
- `utils/salesDashboardExport.ts` builds and downloads the CSV report.
- `useOverviewPrint`, `OverviewPrintDialogs` and `utils/overviewPrintDocument.ts` provide the shared Dashboard/Cashier Shift Overview print flow. The icon-only app-bar button first opens section switches, then a separate paginated print-friendly preview with Change options and Print actions. Header, applied filters, all dashboard content sections, comparison data and footer can be selected independently. Initial choices follow dashboard section visibility. The preview captures the displayed applied results, selected ranking views and chart; refreshes cannot change an open preview. Only the preview's Print action opens browser printing. Filter, language, user or business changes discard the old preview.

Composables keep state scoped to each mounted page/dialog. Shared currency/date utilities, translations, API contracts and Worker handlers remain in their existing shared locations.

## Reporting endpoints

- `GET /api/admin/pos/dashboard` returns `DashboardReport` from `shared/posDashboard.ts`.
- `GET /api/admin/pos/dashboard/review` returns paginated review records. Required `kind`: `reversals`, `cancelled`, `merged`, `voids`, `complimentary`, `overrides`, `reopened`, `cash`, or `variance`. Uses the existing `page`/`page_size` convention.
- `GET /api/admin/pos/dashboard/sales/:id` returns a read-only sale, saved lines, active payments and reopen history. A requested branch/register also scopes this lookup. It intentionally does not constrain the sale's date, so carried-over bills and linked reversals can be opened.

All three endpoints enforce the existing staff session, POS plan, owner/manager and Selling page authorization. Business identity comes from the session. Branch and register IDs are validated against that business.

Common query parameters:

| Parameter | Meaning |
| --- | --- |
| `from`, `to` | Inclusive business dates, `YYYY-MM-DD`; default to month-to-date in the business timezone. An explicit `from` without `to` selects that single date. |
| `branch_id`, `profile_id` | Optional business-owned branch/register; a supplied pair must agree |
| `comparison` | `previous` (default), `week` (same dates shifted seven days), or `off` |

Ranges are limited to 366 days. The combined selected/comparison scope is limited to 50,000 paid records; larger requests explicitly fail with a smaller-period suggestion, never return truncated totals. The Worker reads bounded pages ordered by business date and ID, aggregates using integer minor-unit conversions, and sends only summaries/rankings to the browser. A changed paid-record fingerprint rejects a report assembled across different sale revisions with `DASHBOARD_CHANGED`.

## Definitions

Financial KPIs, VAT, revenue charts and sales breakdowns use closed (`paid`) bills and the signed documents created when a closed bill is voided. Open, submitted, bill-requested, reopened and cancelled unpaid bills are excluded, even if they have payment records. Live operations reports pending bills separately.

The KPI cards show one **Sales Revenue** value in place of separate gross/net cards: net sales plus VAT, after discounts and voids, excluding tips and rounding adjustments. Its comparison uses the same calculation for the previous period. The sales summary retains the gross/net breakdown, and CSV includes Sales Revenue alongside those details.

- **Gross sales:** pre-tax subtotal of original paid bills. Complimentary items use their saved zero price; this is not a reconstruction of list-price revenue.
- **Discounts:** item and bill discounts on original paid bills. Reporting-currency discounts equal converted gross less converted original net so the sales bridge reconciles.
- **Reversals:** negated pre-tax net value of paid reversal documents, posted on their own business dates.
- **Net sales:** gross minus discounts minus reversals; excludes tax, tips, open bills and cancellations.
- **Completed bills:** original paid documents, including originals subsequently reversed; excludes reversal documents.
- **Average bill:** original paid revenue after discounts, before reversals, divided by completed bills. Branch/cashier averages use the same rule.
- **Payments collected:** active tender, change and reversal entries, including tips. Payments cancelled by reopening are excluded.
- **Guests:** recorded guest covers on original paid bills, with coverage shown; missing counts are not estimated.
- **Payment / FX difference:** collected minus net sales, tax, tips and settlement rounding. This is a reconciliation difference, not necessarily solely an FX adjustment.

USD uses cents and KHR uses whole riel. Direct and reciprocal conversions use the saved per-sale exchange rate and integer arithmetic, with symmetric rounding for negative reversals. Missing/invalid rates produce visible incomplete-report warnings. Cash review and closing counts remain in their actual currencies.

The sales summary shows saved tax components by name/rate, followed by Total VAT. `tax_breakdown` uses the three saved bill tax amounts and historical tax rule, includes signed voids, and allocates currency-conversion rounding cumulatively so components sum to the reported tax total. Legacy header differences are shown as Unallocated VAT. CSV includes the same breakdown.

Product/category/revenue-group sales exclude voids and allocate bill discounts only to eligible, previously undiscounted lines, with deterministic cumulative remainders. Converted line allocations sum to the converted bill net. Unexplained legacy/header differences appear as an unallocated adjustment. Product lists show the top ten by revenue or quantity; category/revenue-group breakdowns contain all groups. Quantity includes signed reversals and supports three decimal places.

The Daily revenue chart defaults to month-to-date and uses `daily_trend`, including dates with zero sales. Revenue means net sales before VAT and tips. The API retains `trend` for hourly single-day reporting; hourly data uses settlement time in the configured timezone. Records lacking settlement time remain in daily totals. Comparisons cover complete business dates; the report info tooltip explains in-progress periods.

## Operations, freshness and export

Live bills, table occupancy and active shifts follow branch/register filters independently of the reporting dates. Bills older than 60 minutes and shifts longer than 12 hours are highlighted. Occupancy counts distinct tables, including multiple bills on one table only once.

Void/item-edit review follows the bill's business date. Cash movements, sale reopens and closing variances follow local event dates. Where no item-edit timestamp/actor exists, the UI uses the bill's latest update/operator and explicitly explains that limitation. Merge cancellations are separated from genuine cancellations. Closing differences use current closed-shift counts; reopened shifts no longer appear as closed until closed again.

The page refreshes every 60 seconds while visible, cancels superseded requests, and retains a labeled last-successful report after errors. Filters live in the URL. Sales-list drill-downs preserve the date, branch, register and sale-type filters and retain the list's existing column/export features.

The overflow menu contains Export CSV and Dashboard settings. Settings allow each dashboard section to be shown or hidden. Save persists preferences in browser local storage per business/user; Cancel discards edits, and Show all restores the default selections. Visibility affects presentation only; exports retain the complete report. Mobile exposes basic date presets and opens advanced filters in a bottom sheet.

Refresh is in the page app bar. Displayed report dates use DD/MM/YYYY. The chart's top-right View data button opens the selected metric's table in a desktop modal or a mobile bottom sheet; comparison columns follow the current comparison filter.

Branch and POS profile filters are shown only when more than one actual choice is available, excluding the All option. Profile choices follow the selected branch; the same rule applies to the mobile filter draft. The desktop filter grid adjusts to the visible controls.

CSV exports include the exact displayed snapshot, date/filter/currency metadata, summaries, comparison values, chart data, rankings, original payment currencies, live totals and review counts. UTF-8 BOM supports Khmer spreadsheet display; formula-like text is escaped.

## Deployment and checks

The Worker caches the completed days in the selected and comparison periods. A later checkout can reuse their totals, rankings and sale exception counts while refreshing today's sales, occupancy and cash activity. Backdated edits invalidate the historical results. Each page request checks access and the cache revision in D1.

Apply migrations through `0155_cashier_overview_ledger_cache.sql`, then deploy the Control Worker before or together with the Control frontend.

Checks:

```sh
npm run typecheck -w @menuflow/control
npm run build -w @menuflow/control
node --test tests/pos-dashboard-math.test.mjs
node --test --test-name-pattern="sales dashboard" tests/pos-api.test.mjs
npm run test:pos-api
```

The tests exercise mixed currencies, signed and reciprocal rounding, item/bill discounts, guest coverage, prior-period reversals, split settlement rounding, reopened payments, old open bills, exception lists, report pagination, date validation, tenant/page/role access, export safety and translation completeness. Browser verification additionally needs an available authenticated Control session.
