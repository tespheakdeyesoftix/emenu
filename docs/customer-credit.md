# Customer credit and invoice repayments

Admin Control → Selling → Customers now shows current credit in separate USD and KHR amounts. Open **View** or the customer name for contact details, last completed purchase, net completed spending, outstanding On Account invoices, and repayment history. UI dates and timestamps use DD/MM/YYYY; API dates remain ISO dates/timestamps.

## Storage and read cost

- `customer_credit_balances`: one indexed row per `(business_id, customer_id, currency)`. Contains signed On Account charges, posted repayments, generated `balance_minor`, and update time.
- `customer_repayments`: immutable collection header with payment method snapshot, currency, amount, payment date, reference, note, operator, idempotency key/hash, and posted/void audit fields.
- `customer_repayment_allocations`: one row per repayment/invoice; the composite repayment foreign key includes business, customer, and currency. Insert guards also verify the invoice belongs to that same customer and tenant.
- `sale_payments.payment_type_group`: a frozen server-resolved group; refund payments inherit their original payment's group.

The admin customer page reads only the selected customers' summary rows in one additional indexed query. It never aggregates all sale payments for a customer list. Detail statistics and invoice history are loaded only when requested, using customer-scoped indexes and paginated history. There is no periodic full-history recalculation or background polling for customer balances.

The first migration performs one backfill. Legacy payment groups are inferred once from the current business payment-type definitions, falling back to the recorded payment kind where a definition no longer exists. A deleted or previously reclassified historical method cannot be reconstructed with certainty; review any such legacy On Account payments before relying on opening balances. New payments retain the resolved group, including saved server payment-type snapshots for offline imports.

## Balance rules

`balance_minor = active On Account payment amounts − posted allocated repayments`

Only the On Account portion of mixed payments becomes debt. FOC is excluded. Active payments on partially paid admin invoices also count; cancelled invoices and payments cancelled by reopening do not. Signed refund payments reduce charges. USD cents and whole KHR riel remain separate; there is no exchange-rate conversion of customer debt.

Database triggers maintain the summary in the same transaction as sale/payment writes, including admin edits, native checkout, offline imports, reopening, refunds, and deletion. Customer transfers move the debt to the correct account. The transaction history remains the source of truth. No changes to the POS application are required.

## Repayment workflow

1. Open the customer and choose **Record repayment**.
2. Select currency, collection payment type and payment date.
3. Select one or more outstanding invoices and set each allocation. Amounts may be less than the remaining balance for installments. An invoice with credit in both currencies is repaid separately in each currency.
4. Add an optional reference/note and save. The allocation sum is the collection total.

The header and all allocations commit atomically. An allocation cannot exceed the invoice's outstanding credit, including during concurrent requests. Retrying the same payload with the same `Idempotency-Key` returns the original record; reusing the key for a different payload is rejected. Collection methods must belong to the business and match the currency; On Account and FOC are excluded.

Voiding requires a reason, restores the affected invoice balances exactly once, and retains the original allocation audit trail. Recorded repayments are not editable. Void and replace a repayment to correct it. Before reopening, cancelling, changing the customer of, or reversing an allocated invoice, void the relevant repayments first and reallocate/re-record them as appropriate. Repayments do not rewrite sale payments or increase sale revenue, and are separate from POS cash drawer/shift accounting. This feature records a received collection; it does not initiate a banking transaction.

Customer deletion is blocked while there is debt or any repayment history. Existing customer deletion behavior is retained for other customers. Business/branch/profile data resets report a blocker when selected sales have repayment history so that an audit trail cannot silently disappear. Explicit deletion of an entire business cascades its credit data with the tenant.

## Admin API

All routes inherit Customers page/module visibility, POS plan eligibility, active-subscription write policy, owner/manager authorization, and scoped Super Admin support access. Native POS customer directory payloads remain unchanged; sale payment responses gain the optional additive group snapshot.

| Method | Route                                                         | Result                                                                                      |
| ------ | ------------------------------------------------------------- | ------------------------------------------------------------------------------------------- |
| GET    | `/api/admin/pos/customers`                                    | Paginated customers with `credit_balances` and `total_credit_minor: { USD, KHR }`           |
| GET    | `/api/admin/pos/customers/{id}`                               | Customer with current credit                                                                |
| GET    | `/api/admin/pos/customers/{id}/detail`                        | Information, balance summary, last visit/spend statistics, recent sales, collection methods |
| GET    | `/api/admin/pos/customers/{id}/credit-invoices`               | Outstanding invoice/currency rows; optional `currency`, `page`, `page_size`                 |
| GET    | `/api/admin/pos/customers/{id}/repayments`                    | Paginated posted and void collections with allocations                                      |
| POST   | `/api/admin/pos/customers/{id}/repayments`                    | Record a collection; requires `Idempotency-Key`                                             |
| POST   | `/api/admin/pos/customers/{id}/repayments/{repaymentId}/void` | Void with `{ "reason": "..." }`                                                             |

Example repayment body:

```json
{
  "currency": "USD",
  "payment_type_id": "cash_usd_id",
  "payment_date": "2026-12-03",
  "reference": "Collection 42",
  "note": "First installment",
  "allocations": [
    { "sale_id": "invoice_one_id", "amount_minor": 2000 },
    { "sale_id": "invoice_two_id", "amount_minor": 1000 }
  ]
}
```

This records USD 30.00, allocated as USD 20.00 and USD 10.00. `amount_minor` on the header is optional but must equal the allocation sum when supplied. At most 100 distinct invoices can be allocated in one repayment.

## Checking the projection

Run an indexed, customer-scoped audit when investigating a discrepancy; do not run full-history sums on customer list requests:

```sql
SELECT c.currency, SUM(c.amount_minor) AS source_charged_minor
FROM customer_credit_charges c
WHERE c.business_id = ? AND c.customer_id = ?
GROUP BY c.currency;

SELECT r.currency, SUM(a.amount_minor) AS source_repaid_minor
FROM customer_repayments r
JOIN customer_repayment_allocations a ON a.repayment_id = r.id
WHERE r.business_id = ? AND r.customer_id = ? AND r.status = 'posted'
GROUP BY r.currency;

SELECT currency, charged_minor, repaid_minor, balance_minor
FROM customer_credit_balances
WHERE business_id = ? AND customer_id = ?;
```

Migrations `0137_customer_credit.sql` and `0139_customer_credit_lifecycle.sql` are additive local changes. Production migration/deployment requires a separate authorized action.
