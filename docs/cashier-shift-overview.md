# Cashier Shift Overview

Selling → Cashier Shift Overview appears immediately below Dashboard, at `/selling/shift-overview`. It is a read-only Control page for owners and managers with POS access and the `cashierShiftOverview` page enabled.

The page defaults to open shifts. Filters also support closed or all shifts, branch and POS profile. Branch/profile selectors are hidden when only one actual option is available. Shift lists are paginated in groups of 50.

The overview shows linked working-day and shift metadata, sales revenue, paid bills, average paid bill, voids, cash balances, sales breakdown, payments by method/currency, and the latest ten cash movements. Working-day and cashier-shift reference numbers open the existing record-detail dialogs when the corresponding management page is accessible. Report buttons use the same `OperationSummaryPreview` modal as the Working Days and Cashier Shifts lists, including report type, A4/80mm paper, section visibility and printing. Overview report requests retain the overview API prefix and its independent read-only permission. English and Khmer are supported. No shift mutation, cash movement, cash-drawer command, or Bills to send control is exposed.

The app-bar printer icon opens print options first, with switches for the header, applied filters, working-day/shift details, performance KPIs, cash drawers, recent cash activity, sales breakdown, payments and footer. **Print preview** opens a separate print-friendly modal, with **Change options**, **Close** and **Print** actions. The preview freezes the currently loaded shift overview; USD/KHR drawer and payment groups remain separate, and open shifts omit closing declarations/variances. Changing the selected filters, shift, business or language cancels the preview. The optional compact footer repeats business code, page n/total, and Printed Date: {date} by {operator}. The same flow is shared with Sales Dashboard through `useOverviewPrint`, `OverviewPrintDialogs` and `overviewPrintDocument`.

## Implementation

The app-bar **…** menu exports the currently displayed shift overview to Excel (`.xlsx`) or UTF-8 CSV. It includes the selected filters, working-day/shift details, performance, drawer groups, the displayed recent cash activity, sales breakdown and payment groups. Export uses a frozen snapshot without requesting additional records. Amounts and counts remain numeric, with a separate currency column; missing conversions stay unavailable, and open shifts omit closing declarations/variances. Spreadsheet formula-like text is escaped. Changing the business, user, language, filters or selected shift cancels a pending download.

- UI: `apps/control/src/views/sale_dashboard/CashierShiftOverview.vue`.
- State, fetching and presentation calculations: `composables/useCashierShiftOverview.ts` in the same folder.
- API: `apps/control/worker/cashierShiftOverview.ts`, using the existing business-scoped operation report service and native shift ledger.
- Contract: `shared/cashierShiftOverview.ts`.

All routes below `/api/admin/pos/cashier-shift-overview` accept GET only:

- `/options`: available branches and profiles.
- `/shift-picker` returns a filtered page of shift labels and the branch and register choices in one request. A private cache serves these choices across sales and cash movements. Branch, register, working-date and shift lifecycle edits invalidate the choices.
- `/shifts`: paginated shifts with branch/profile/status filters.
- `/shifts/:id`: overview data.
- `/cashier-shifts/:id/summary-report` and `/working-days/:id/summary-report`: report previews.

The Worker reuses ledger totals for each shift. Checkout, reversal, payment edits, cash movements and changes to the shift's payment configuration invalidate the affected ledger. A checkout at another register can reuse it. Closing declarations and the latest ten movements refresh with the overview.

The page has its own permission; access does not require enabling the separate Working days or Cashier shifts management pages. Business ownership, role and POS-plan checks remain enforced by the existing API layers.

## Amounts and freshness

Sales revenue follows Flutter's shift total: closed-sale amounts after discounts and tax, reduced by signed voids. Open bills are excluded. Tips and currency rounding are shown separately. Paid bills count original paid documents; the average is original billed revenue divided by that count. Missing exchange rates display Unavailable instead of guessing a conversion.

Cash drawers include cash payment methods only. Opening float, cash sales, cash in/out and expected balances remain in their actual currencies. Closed shifts use saved closing counts and show declared amounts and variances. Payments are also grouped by actual currency, including configured methods with zero activity.

The page refreshes once per minute while visible and when returning to the tab. Superseded requests are cancelled. Failed refreshes retain the previous report with its timestamp and show the error. Report previews pause automatic refresh.

## Validation

```sh
npm run typecheck -w @menuflow/control
npm exec -w @menuflow/control -- vite build
node --test --test-name-pattern="Cashier Shift Overview" tests/pos-api.test.mjs
```

Run the test from the repository root. The integration test covers native-total agreement, USD/KHR drawers, cash movements, open-bill exclusion, voids, saved closing counts, report previews, cross-business isolation, page permissions and rejection of writes.
