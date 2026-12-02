# Sale Summary Report

Open **Selling → Reports → Sale Summary Report** (`/selling/reports/sale-summary`).

The report has a basic filter panel (a bottom sheet on mobile), seven KPI cards, an automatically grouped trend chart and a paged grouped table. KPIs show total bills, total quantity, total guest covers, subtotal, discount, total tax and grand total. Date, branch, POS profile and customer are basic filters. Advanced search opens a Frappe UI modal on desktop and mobile with Revenue Group, sale type, table group, table, payment method and reversals. Filters apply with **Run report**; grouping, sorting and pagination use the already-applied filters. The app bar's **View report by** selector supports ten dimensions, including Revenue Group and Sale Type, one at a time.

The chart defaults to net sales from closed bills. The **Chart values** picker can show multiple columns: bill count, quantity, guest covers, subtotal, discounts, net sales, tax and grand total. Monetary values use the primary axis and counts/quantities use a second axis when both units are selected. **View chart data** opens the selected columns in a Frappe UI dialog on desktop and a bottom sheet on mobile; the table scrolls inside the overlay. Selection and legend visibility stay synchronized without another API request, and an empty selection hides the chart.

## Structure

- `apps/control/src/views/reports/sale_reports/sale_summary_report.vue`: Sale Summary entry point; `components/SaleReportPage.vue` shares composition and presentation with the other [Selling reports](sale-reports.md).
- `components/SaleSummaryChart.vue`: chart and accessible tabular alternative.
- `composables/useSaleSummaryReport.ts`: filter state, requests, cancellation, formatting and paging.
- `services/saleSummaryApi.ts`: typed HTTP boundary.
- `shared/saleSummaryReport.ts`: query, response, column and dimension contracts.
- `apps/control/worker/saleSummaryReport.ts`: authenticated tenant-scoped query orchestration.
- `apps/control/worker/saleSummaryMath.ts`: aggregation and deterministic sorting.

## API

`GET /api/admin/pos/reports/sale-summary/options` returns the report's filter choices. Access is governed by the report page independently of Sales and Dashboard permissions.

`GET /api/admin/pos/reports/sale-summary` accepts `from`, `to`, `branch_id`, `profile_id`, `customer_id`, `working_day_id`, `shift_id`, `revenue_group`, `sale_type`, `table_id`, `table_group_id`, `payment_type_id`, `reversals` (`include`, `exclude`, `only`), `group_by`, `sort_by`, `sort_dir`, `page` and `page_size` (10, 25, 50 or 100).

The response separates `meta`, sortable `columns`, full-result `summary`, full-period daily `chart`, paged `rows`, `pagination` and applied `sort`. Money stays in integer minor units, converted using historical sale exchange rates. All response rows are aggregated and sorted on the server; the browser only receives the requested page. The worker reads bounded batches and rejects periods over 3,660 days or 50,000 paid records. A changed sales fingerprint rejects the result rather than returning mixed revisions.

## Calculation rules

Only closed sales are included, using business date. Closing/checkout persists the status as `paid`; there is no separate `closed` database status. This fixed scope applies to KPIs, the chart and grouped rows. Open, submitted, bill-requested, cancelled and reopened bills are excluded. Signed reversals reduce gross sales, discounts, net sales and quantities; they do not increase paid bill counts. Net sales equals gross less discounts and excludes taxes and tips. Payment-method filtering includes each whole matching bill once, including split tenders.

Guest covers sum recorded counts once per original closed bill; missing counts contribute zero and reversal documents do not duplicate covers. Tax and grand total use the saved bill's `tax_minor` and `total_minor`, converted using its historical exchange rate. Grand total preserves saved tax treatment and rounding; separately recorded tips are not added. KPI totals cover the full filtered result, independently of grouping and pagination.

Product/category/revenue groups allocate bill discounts using the existing dashboard allocation rules. Unexplained header adjustments appear in an explicit adjustment row. Bill counts and guest covers can overlap between these groups; each group counts a matching bill and its covers once, while the KPI and total count each bill once. The table includes guest covers and allocated total tax; tax rows reconcile to the full-result tax total, including an adjustment row for bills without lines. Average bill is not a table column or sorting option. Table groups reflect current table assignments, since historical sales do not snapshot table groups. Missing historical exchange rates fail the report explicitly.

Revenue Group filtering includes only matching non-void items, using the revenue group saved on each sale line. Allocate bill discounts and currency rounding across all lines before selecting matching items, so filtering never shifts another group's share to the selected items. Tax uses saved line amounts, recalculated with the saved bill tax rule only where a bill discount changes the line. Header tax residuals and total rounding are allocated cumulatively by absolute item net value (falling back to subtotal, then equal weights for zero-value lines). Bill counts and guest covers count each matching original closed bill once; guest covers are not divided among items. All grouped rows and chart amounts use this same item scope. Filter options include configured and historical revenue groups, including disabled groups for historical reporting.

This initial version recomputes the filtered aggregates on page or sort changes. A future cached report snapshot can reuse the same response contract for larger workloads.

Chart presentation uses the applied date range: 1–31 days groups by date, 32–90 days by calendar week (Monday–Sunday), 91–730 days by month, and longer ranges by year. The API keeps daily measures for every selectable chart column; the shared chart helper sums them into calendar buckets, including zero periods. Partial boundary periods include only selected dates. Bills and guest covers count once per original closed bill, and daily amounts use the same discounts, tax, currency conversion and matching-item revenue scope as the KPIs. The chart subtitle identifies the interval, and the chart-data dialog/bottom sheet shows the exact start and end dates of each bucket. This grouping is independent of the table dimension. The 50,000-record limit still applies to multi-year queries.

The table column order is row group, bill count, quantity, guest covers, subtotal, discount, total tax, grand total. It defaults to sorting by grand total descending. Grand total rows preserve allocated saved bill totals and rounding. The expand button opens the same table in a full-screen Frappe UI dialog with shared sorting and pagination state.

Sale Type grouping uses the bill's saved sale-type code and the business sale-type display name, falling back to the code for historical types. The existing Sale Type selection in Advanced search filters all report sections and can be combined with Sale Type grouping.

Desktop grouping uses selectable Frappe UI button chips; mobile keeps the Select dropdown. A group change highlights immediately and debounces the report request for one second after the final change. Superseded requests are cancelled, and explicit refresh/filter/sort/page actions consume any pending group change without a second delayed request. Timers are cleaned up when leaving the report.

Table and Table group are shown independently in the grouping choices and Advanced search only when the business has records of that type in the report filter options. This applies to desktop chips and the mobile grouping dropdown.

Advanced search includes searchable Working Day and Cashier Shift controls with date/document labels. Working days follow the selected branch; shifts follow branch, POS profile and working day. Incompatible shift selections clear when their parent filters change. The API applies both IDs to the saved sale fields and scopes all options to the current business, including historical closed days/shifts. Dates and other report filters remain combined with these selections.

The chart type selector uses Frappe UI Line, Bar and Area charts. Changing type is presentation-only: it reuses the grouped data without reloading the report, and keeps the chart-data overlay unchanged.
`Show values` uses a Frappe UI switch to toggle data labels on line, bar and area charts, formatted separately as money or numbers for each series. It is off initially and retains its selection when changing chart type during the report session.

The app-bar print icon opens a Frappe UI options dialog. Users can include the header, applied filters, seven KPI cards and chart independently, and choose at least one table column. Printing retains the canonical column order and current chart type/value labels. Choices affect printing only and persist while this report is mounted.

The printed header shows the centered report title and the date range once as `Date: DD/MM/YYYY - DD/MM/YYYY`, without a business-name heading. Selected filters appear below it. When the header is hidden, the date range moves into the filters section. Empty “All” selections and the default “Include reversals” option are omitted; “Exclude reversals” and “Reversals only” remain visible when applied.

Report dates use `DD/MM/YYYY` throughout desktop/mobile scope labels, chart axes/tooltips, chart-data periods, Date-grouped rows and Working Day/Cashier Shift choices, including printed output. Month groups/axis labels use `MM/YYYY`; Year groups retain `YYYY`. Shared presentation formatting preserves raw ISO values for requests, calendar aggregation and chronological sorting.

Print options include **Show report footer**, enabled by default across all Selling reports. When enabled, each printed page has a compact footer: business code on the left, `Page n/total` centered, and `Printed Date: DD/MM/YYYY HH:mm by {user}` on the right. Disabling it removes the entire report footer and lets the report content use that space. Dates use the business timezone without a timezone label; support sessions use the actual support actor. `paginateSaleSummaryDocument.ts` measures the loaded fonts and images, divides the report into explicit A4 landscape pages and fills page counters after pagination. Each page uses 12 mm top/side padding and a reduced 6 mm bottom padding. An enabled footer stays at the bottom even when the last page has only a few rows, independently of the other section switches. The printed chart uses the selected series, axes and a color legend.

`output=print` on the report endpoint returns all sorted groups in a single consistent response, with a 10,000-group limit and the existing record/date/access limits. Print requests use the displayed report's applied filters, grouping and sorting, never unsubmitted filter edits. `composables/useSaleSummaryPrint.ts` prepares the snapshot; `services/saleSummaryPrintHtml.ts` escapes and formats a standalone A4 landscape document; `services/printSaleSummaryDocument.ts` renders the fresh chart, loads fonts/images and opens the browser print dialog. Table headers repeat on subsequent pages; the summary total appears once. Closing the options dialog cancels preparation.

The app-bar **…** menu provides **Export to Excel**. `output=export` returns the same complete, sorted snapshot as printing under the same access and size limits. `useSaleSummaryExport.ts` exports all eight table columns and the full-result total row to a real `.xlsx` using the existing table export utility. USD amounts are converted from minor units to decimal amounts; KHR values remain whole-unit amounts. Currency is shown in money-column headers, dates use the report display format, and labels are stored as text so formula-like names do not execute. Requests are cancelled on navigation; unsubmitted filters and print-column choices do not change the export.

The same menu includes independent Frappe UI switches for **Show KPI summary** and **Show chart**, both enabled initially. KPI/chart visibility, chart type, value labels and selected chart measures are saved immediately to local storage under `sale-summary-view-v1:{businessId}:{userId}` and restored when reopening the report. Empty chart selections are preserved; unknown values and malformed saved data fall back to valid defaults. Preferences are scoped to the signed-in user and business, and storage failures do not interrupt report use. Chart settings remain intact when the chart is hidden and shown again.
