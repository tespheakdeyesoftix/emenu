# Sale Analytics Report

Selling → Reports → Sale Analytics Report is a cross tab built from the same closed-sale financial scope as Sale Summary. It has a separate `saleAnalyticsReport` permission and page at `/selling/reports/sale-analytics`.

The default layout is Category rows × Date columns, Grand total, measure subcolumns, and this month's business-date range. Choose up to two ordered dimensions on each axis. Dimensions include Category, Product, Revenue Group, Sale type, Date, Month, Quarter, Year, Table group, Table, POS profile, Cashier, Customer, Delivery company and Branch. Table options disappear when no corresponding records exist. A dimension can appear only once across both axes; calendar nesting must run from coarse to fine (Year → Quarter → Month → Date). Swap axes transposes the configuration.

The configuration dialog becomes a bottom sheet on mobile. Apply commits the draft once; Apply and Swap wait one second before loading and cancel obsolete requests. The shared Sale Summary filter component and composable handle dates, branch, POS profile, customer and advanced filters. Basic mobile filters use a bottom sheet; Advanced Search remains a dialog. Branch is hidden with zero or one record.

Measure subcolumns support one to three values. Stacked values support one to seven labelled values per cell. The canonical order is Bill count, Quantity, Guest covers, Subtotal, Discounts, Total tax, Grand total. Switching to subcolumns with more than three selected values requires an explicit selection change; values are never silently removed.

Groups start collapsed. Each axis supports individual expansion, Expand all, and Collapse all, with separate paging. Rows default to 25 per page (10/25/50/100); column groups default to six on desktop and three on mobile (3/6/12). The table identifies the visible column numbers and first/last labels separately from the full applied date range. Date columns offer **View end date** to jump directly to the final column page; first/last page controls also appear beside previous/next. Changing column pages resets horizontal scrolling to the start of that page. The row label, multi-level header and total row stay visible while scrolling; the table can expand to a fullscreen dialog. Sort by row label, whole row total or a specific column/measure. Sorting retains nested parents with their children.

## API

Both endpoints require authentication, the business's Selling module and POS plan access, and the report's own page permission:

- `GET /api/admin/pos/reports/sale-analytics/options`
- `POST /api/admin/pos/reports/sale-analytics/query`

The POST endpoint is a read-only query and remains available with an expired subscription's read-only access. It performs no data writes.

```json
{
  "filters": {"from":"2026-01-01","to":"2026-12-31","revenue_group":""},
  "layout": {
    "rows":["category","product"], "columns":["quarter","month"],
    "measures":["quantity","total_minor"], "mode":"subcolumns",
    "rowTotals":true, "columnTotals":true
  },
  "expansion":{"rows":[],"columns":[],"allRows":false,"allColumns":false},
  "sort":{"target":"total","measure":"total_minor","columnKey":"","direction":"desc"},
  "rowPage":1, "columnPage":1, "rowPageSize":25, "columnPageSize":6,
  "output":"paged"
}
```

`sort.target` is `label`, `total` or `cell`; `columnKey` comes from a returned node. Node keys encode ordered dimension/ID pairs, never translated labels. For each axis, expansion keys are expanded groups when `allRows`/`allColumns` is false, and collapsed exceptions when it is true.

The response contains `meta`, validated `layout`, `expansion`, `sort`, visible `rows`, visible `columns`, relevant `columnParents`, a windowed `cells[rowKey][columnKey]` map, full-scope `summary` and independent `pagination.rows` / `pagination.columns`. Every node includes its full path, parent, nesting level, expansion state and full-scope totals. `null` cells are outside the selected calendar scope; zero-value cells are valid periods with no sales.

## Calculation and limits

`saleReportSource.ts` is shared with the six flat reports: closed bills are stored as `status='paid'`; business date selects the period, signed reversals subtract amounts and quantity, and original bills alone contribute bill/guest counts. Non-void item facts reuse Sale Summary's saved-rate currency conversion and integer bill-discount/tax/rounding allocations. Revenue Group filtering happens after allocation and includes only matching items. Unattributed header residuals appear as explicit Bill adjustments for item dimensions.

Bill and guest counts are distinct within each intersection, parent subtotal and overall total. Summing overlapping product/category counts can exceed the full total. Row/column totals cover all filtered results, independently of paging and collapsed groups.

Date, Month, Quarter and Year axes fill every in-range calendar period, including zero periods and leap days. Quarters use January–March, April–June, July–September, October–December. Month or Quarter opposite a Year dimension uses month/quarter components for year comparisons; dates retain their complete dates. Partial-range combinations outside the selected scope are `null`.

The worker streams sales in batches of 500, with a maximum 50,000 sales and 3,660 calendar days. The first pass discovers axis nodes and totals; the second computes only requested intersections. Revision fingerprints reject changes during calculation. An axis/expanded axis is limited to 50,000 nodes. The browser receives only its row and column windows.

## Chart, output and preferences

The chart follows the visible windows, compares one selected measure across up to five groups on the opposite axis and excludes expanded parent subtotals. Automatic X-axis selection favors a time axis; Month/Quarter × Year favors the component axis. Users can select either axis, line/bar/area, point/bar values and comparison groups. Chart data opens in a desktop dialog or mobile bottom sheet. KPI and chart visibility are independent.

Print/export repeats the applied query with `output=print|export` to include every displayed expanded row/column across pages. Print can instead use `currentColumnsOnly=true`; this retains all rows and only the current column window. Outputs stop at 10,000 rows or 100,000 value cells, asking the user to narrow or collapse the layout. Wide print output uses column bands with repeated row labels and multi-level headers. Header, filters, KPIs, chart, footer and selected measures are configurable. The chart captures the current comparison window. The compact footer repeats on every generated page: business code left, Page n/total centered, Printed Date: {date} by {operator} right.

Excel uses actual numeric cells with merged hierarchy headers, frozen row labels/headers and full-scope totals. Stacked screen values become numeric measure subcolumns in Excel. Money headers include the business currency. Text uses inline strings, preventing formula execution.

The local-storage record `sale-analytics-layout-v1:{businessId}:{userId}` retains applied axes, value layout, selected measures, total visibility, sort, chart settings/comparison keys, KPI/chart visibility and column window size. Reopening starts collapsed on page one. Records validate on restoration; corrupt or unavailable storage uses defaults. Business/user changes cancel pending queries/output and restore that identity's own settings.

Validation: `tests/sale-analytics.test.mjs` covers financial parity, distinct counts, true item intersections, transposition, nesting, time comparisons, leap periods, null versus zero, pagination, sorting, output limits, preferences, Excel and print HTML. The Sale Analytics case in `tests/pos-api.test.mjs` covers the real worker endpoint, filters, tenant/page access, closed-only scope, snapshots and read-only subscriptions.
