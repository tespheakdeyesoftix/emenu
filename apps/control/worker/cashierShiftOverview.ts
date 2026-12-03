import type { CashierShiftOverview } from '../../../shared/cashierShiftOverview';
import type { OperationCount, OperationDetail, OperationRecord, OperationSalesTotal } from '../../../shared/posOperations';
import { readBusinessOperationDetail, readBusinessOperations, readOperationOptions } from './posAdminOperations';
import { convertDashboardMoney, roundRatio } from './posDashboardMath';
import { respond, sql } from './posApiCore';

export async function handleCashierShiftOverview(request: Request, url: URL, db: D1Database, businessId: string, role: string, path: string) {
  if (request.method !== 'GET') return respond({ error: 'Method not allowed', code: 'METHOD_NOT_ALLOWED' }, 405);
  const suffix = path.slice('/cashier-shift-overview'.length);
  if (suffix === '/options') return readOperationOptions(db, businessId);
  if (suffix === '/shifts') return readBusinessOperations(db, url, businessId, 'cashier-shifts');
  const report = suffix.match(/^\/(cashier-shifts|working-days)\/([a-zA-Z0-9_-]{1,80})\/summary-report$/);
  if (report) return readBusinessOperationDetail(db, businessId, role, report[1] as 'cashier-shifts' | 'working-days', report[2], true);
  const match = suffix.match(/^\/shifts\/([a-zA-Z0-9_-]{1,80})$/);
  if (!match) return respond({ error: 'Not found' }, 404);
  // Reuse the native shift ledger through the business-scoped read-only report service.
  const detail = await (await readBusinessOperationDetail(db, businessId, role, 'cashier-shifts', match[1])).json() as OperationDetail;
  const { record, summary } = detail;
  const workingDay = record.working_day_id ? await sql(db, `SELECT d.id,d.document_number,d.branch_id,b.name AS branch_name,
    d.business_date,d.timezone,d.opened_at,d.closed_at,d.base_currency,
    (SELECT display_name FROM users WHERE id=d.opened_by) AS opened_by_name,
    (SELECT display_name FROM users WHERE id=d.closed_by) AS closed_by_name
    FROM working_days d JOIN branches b ON b.id=d.branch_id AND b.business_id=d.business_id
    WHERE d.business_id=? AND d.id=?`, businessId, record.working_day_id).first<OperationRecord>() : null;
  let incomplete = false;
  function total(field: keyof OperationSalesTotal): number | null {
    let value = 0;
    for (const row of summary.sales) {
      const amount = Number(row[field] ?? 0);
      const converted = amount === 0 ? 0 : convertDashboardMoney(amount, row.currency, record.base_currency, row.currency, String(row.exchange_rate ?? ''));
      if (converted === null) { incomplete = true; return null; }
      value += converted;
      if (!Number.isSafeInteger(value)) throw new Error('Shift amount exceeds reporting limit');
    }
    return value;
  }
  const paidBills = summary.sales.reduce((sum, row) => sum + row.paid_bills, 0);
  const billed = total('billed_minor');
  const totals = { revenue: total('amount_minor'), billed, refunds: total('refunds_minor'), discounts: total('discount_minor'),
    tax: total('tax_minor'), tips: total('tip_minor'), rounding: total('currency_rounding_minor'), paid_bills: paidBills,
    average: billed === null || !paidBills ? null : roundRatio(BigInt(billed), BigInt(paidBills)), incomplete };
  const counts = summary.drawer_counts as (OperationCount & { payment_kind: string })[];
  const drawers = counts.filter(row => row.payment_kind === 'cash').map(row => {
    const closed = record.closed_at ? summary.closing_counts.find(c => c.payment_type_id === row.payment_type_id && c.currency === row.currency) : undefined;
    return { ...row, ...(closed || {}) };
  });
  const payments = new Map(summary.payments.map(row => [row.payment_type_id + ':' + row.currency, row]));
  for (const row of counts) {
    const key = row.payment_type_id + ':' + row.currency;
    if (!payments.has(key)) payments.set(key, { payment_type_id: row.payment_type_id, payment_type_name: row.payment_type_name, currency: row.currency, amount_minor: 0 });
  }
  const result: CashierShiftOverview = { generated_at: new Date().toISOString(), record, working_day: workingDay, totals,
    drawers, payments: [...payments.values()], movements: summary.movements.filter(row => row.kind !== 'opening').slice(-10).reverse() };
  return respond(result);
}
