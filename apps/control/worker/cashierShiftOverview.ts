import type { CashierShiftOverview } from '../../../shared/cashierShiftOverview';
import type { OperationCount, OperationDetail, OperationRecord, OperationSalesTotal } from '../../../shared/posOperations';
import { cachedOperationDirectory, cashierPickerRevision, readBusinessOperationDetail, readBusinessOperations, readOperationOptions, readOperationRecord } from './posAdminOperations';
import { convertDashboardMoney, roundRatio } from './posDashboardMath';
import { choice, optionalText, pageOf, pagination, recordId, respond, sql } from './posApiCore';
import { cachedReportData, cachedReportResponse } from './saleReportCache';
import { saleTotals, periodPayments } from './posApiShiftReports';
import { expectedCounts } from './posApiShifts';

function shiftLedger(db: D1Database, url: URL, businessId: string, id: string) {
  return cachedReportData(db, url, businessId, ['cashier-ledger-v1', id], async () => {
    const [sales, payments, counts] = await db.batch([
      saleTotals(db, 'shift_id', id), periodPayments(db, 'shift_id', id), expectedCounts(db, id),
    ]);
    return { saleRows: sales.results as OperationSalesTotal[], tenders: payments.results as OperationDetail['summary']['payments'],
      counts: counts.results as (OperationCount & { payment_kind: string })[] };
  }, undefined, async () =>
    await sql(db, 'SELECT token FROM cashier_overview_ledger_revisions WHERE shift_id=?', id).first<string>('token')
    ?? await sql(db, `INSERT INTO cashier_overview_ledger_revisions(shift_id,token) VALUES (?,?)
      ON CONFLICT(shift_id) DO UPDATE SET token=cashier_overview_ledger_revisions.token RETURNING token`, id, crypto.randomUUID()).first<string>('token'));
}

function readShiftPicker(db: D1Database, url: URL, businessId: string) {
  const { searchParams } = url;
  const filters = ['s.business_id=?'], values = [businessId];
  for (const field of ['branch_id', 'profile_id'] as const) {
    const value = searchParams.get(field);
    if (value !== null) { recordId(value, field); filters.push(`s.${field}=?`); values.push(value); }
  }
  const status = searchParams.get('status');
  if (status !== null) {
    choice(status, 'status', ['open', 'closed'] as const);
    filters.push(status === 'open' ? 's.closed_at IS NULL' : 's.closed_at IS NOT NULL');
  }
  const search = optionalText(searchParams.get('q'), 'shift search', 120) ?? '';
  const joins = `FROM cashier_shifts s JOIN pos_profiles p ON p.business_id=s.business_id AND p.id=s.profile_id
    LEFT JOIN working_days d ON d.business_id=s.business_id AND d.id=s.working_day_id`;
  if (search) {
    const pattern = '%' + search.replace(/[\\%_]/g, '\\$&') + '%';
    filters.push(`(s.document_number LIKE ? ESCAPE '\\' OR s.id LIKE ? ESCAPE '\\'
      OR p.name LIKE ? ESCAPE '\\'
      OR coalesce(d.business_date,s.business_date,date(s.opened_at)) LIKE ? ESCAPE '\\'
      OR strftime('%d/%m/%Y',coalesce(d.business_date,s.business_date,date(s.opened_at))) LIKE ? ESCAPE '\\')`);
    values.push(pattern, pattern, pattern, pattern, pattern);
  }
  const pageUrl = new URL(url);
  const { limit } = pagination(url);
  pageUrl.searchParams.set('page_size', String(Math.min(limit, 20)));
  const where = filters.join(' AND ');
  return cachedReportResponse(db, url, businessId, ['cashier-shift-picker-v2', searchParams.get('branch_id'),
    searchParams.get('profile_id'), status, search, searchParams.get('page'), pageUrl.searchParams.get('page_size')], async () => {
    const [directory, page, total] = await Promise.all([
      cachedOperationDirectory(db, url, businessId),
      pageOf(db, pageUrl, 'records', `SELECT s.id,s.document_number,p.name AS profile_name,
        coalesce(d.business_date,s.business_date,date(s.opened_at)) AS business_date
        ${joins}
        WHERE ${where} ORDER BY s.opened_at DESC,s.id DESC`, values),
      sql(db, `SELECT count(*) AS count ${search ? joins : 'FROM cashier_shifts s'} WHERE ${where}`, ...values).first<number>('count'),
    ]);
    return respond({ ...page, total: total ?? 0, options: directory.data });
  }, () => cashierPickerRevision(db, businessId));
}

export async function handleCashierShiftOverview(request: Request, url: URL, db: D1Database, businessId: string, role: string, path: string) {
  if (request.method !== 'GET') return respond({ error: 'Method not allowed', code: 'METHOD_NOT_ALLOWED' }, 405);
  const suffix = path.slice('/cashier-shift-overview'.length);
  if (suffix === '/options') return readOperationOptions(db, url, businessId);
  if (suffix === '/shift-picker') return readShiftPicker(db, url, businessId);
  if (suffix === '/shifts') return readBusinessOperations(db, url, businessId, 'cashier-shifts');
  const report = suffix.match(/^\/(cashier-shifts|working-days)\/([a-zA-Z0-9_-]{1,80})\/summary-report$/);
  if (report) return readBusinessOperationDetail(db, businessId, role, report[1] as 'cashier-shifts' | 'working-days', report[2], true, url);
  const match = suffix.match(/^\/shifts\/([a-zA-Z0-9_-]{1,80})$/);
  if (!match) return respond({ error: 'Not found' }, 404);
  const record = await readOperationRecord(db, businessId, 'cashier-shifts', match[1]);
  const id = record.id;
  const { data: { saleRows, tenders, counts } } = await shiftLedger(db, url, businessId, id);
  const [activity, closing] = await db.batch([
    sql(db, `SELECT f.id,f.kind,f.currency,f.amount_minor,f.created_at,f.reason,u.display_name AS created_by_name
      FROM cash_floats f LEFT JOIN memberships m ON m.user_id=f.created_by AND m.business_id=?
      LEFT JOIN users u ON u.id=m.user_id WHERE f.shift_id=? AND f.kind<>'opening'
      ORDER BY f.created_at DESC,f.id DESC LIMIT 10`, businessId, id),
    ...(record.closed_at ? [sql(db, 'SELECT * FROM cashier_shift_closing_counts WHERE shift_id=?', id)] : []),
  ]);
  const workingDay = record.working_day_id ? await sql(db, `SELECT d.id,d.document_number,d.branch_id,b.name AS branch_name,
    d.business_date,d.timezone,d.opened_at,d.closed_at,d.base_currency,
    (SELECT display_name FROM users WHERE id=d.opened_by) AS opened_by_name,
    (SELECT display_name FROM users WHERE id=d.closed_by) AS closed_by_name
    FROM working_days d JOIN branches b ON b.id=d.branch_id AND b.business_id=d.business_id
    WHERE d.business_id=? AND d.id=?`, businessId, record.working_day_id).first<OperationRecord>() : null;
  let incomplete = false;
  function total(field: keyof OperationSalesTotal): number | null {
    let value = 0;
    for (const row of saleRows) {
      const amount = Number(row[field] ?? 0);
      const converted = amount === 0 ? 0 : convertDashboardMoney(amount, row.currency, record.base_currency, row.currency, String(row.exchange_rate ?? ''));
      if (converted === null) { incomplete = true; return null; }
      value += converted;
      if (!Number.isSafeInteger(value)) throw new Error('Shift amount exceeds reporting limit');
    }
    return value;
  }
  const paidBills = saleRows.reduce((sum, row) => sum + row.paid_bills, 0);
  const billed = total('billed_minor');
  const totals = { revenue: total('amount_minor'), billed, refunds: total('refunds_minor'), discounts: total('discount_minor'),
    tax: total('tax_minor'), tips: total('tip_minor'), rounding: total('currency_rounding_minor'), paid_bills: paidBills,
    average: billed === null || !paidBills ? null : roundRatio(BigInt(billed), BigInt(paidBills)), incomplete };
  const declared = (closing?.results ?? []) as OperationCount[];
  const drawers = counts.filter(row => row.payment_kind === 'cash').map(row => {
    const closed = declared.find(c => c.payment_type_id === row.payment_type_id && c.currency === row.currency);
    return { ...row, ...(closed || {}) };
  });
  const payments = new Map(tenders.map(row => [row.payment_type_id + ':' + row.currency, row]));
  for (const row of counts) {
    const key = row.payment_type_id + ':' + row.currency;
    if (!payments.has(key)) payments.set(key, { payment_type_id: row.payment_type_id, payment_type_name: row.payment_type_name, currency: row.currency, amount_minor: 0 });
  }
  const result: CashierShiftOverview = { generated_at: new Date().toISOString(), record, working_day: workingDay, totals,
    drawers, payments: [...payments.values()], movements: activity.results as CashierShiftOverview['movements'] };
  return respond(result);
}
