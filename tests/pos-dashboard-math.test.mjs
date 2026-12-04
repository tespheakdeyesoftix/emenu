import assert from 'node:assert/strict';
import { before, test } from 'node:test';
import { mkdir, readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import { pathToFileURL, fileURLToPath } from 'node:url';
const root = fileURLToPath(new URL('../', import.meta.url));
const require = createRequire(new URL('../apps/control/package.json', import.meta.url));
let math, csv;
before(async () => {
  const directory = resolve(root, '.wrangler/dashboard-math-tests'); await mkdir(directory, { recursive: true });
  await require('esbuild').build({ entryPoints: [resolve(root, 'apps/control/worker/posDashboardMath.ts'), resolve(root, 'apps/control/src/views/sale_dashboard/utils/salesDashboardExport.ts')], entryNames: '[name]', outdir: directory, bundle: true, platform: 'node', format: 'esm', outExtension: { '.js': '.mjs' } });
  math = await import(pathToFileURL(resolve(directory, 'posDashboardMath.mjs')));
  csv = await import(pathToFileURL(resolve(directory, 'salesDashboardExport.mjs')));
});
test('dashboard converts saved direct/reciprocal exchange rates in integer minor units', () => {
  const convert = math.convertDashboardMoney;
  assert.equal(convert(251, 'USD', 'KHR', 'USD', '4100'), 10291);
  assert.equal(convert(8200, 'KHR', 'USD', 'USD', '4100'), 200);
  assert.equal(convert(8000, 'KHR', 'USD', 'KHR', '0.00025'), 200);
  assert.equal(convert(100, 'USD', 'KHR', 'KHR', '0.00025'), 4000);
  assert.equal(convert(20, 'KHR', 'USD', 'KHR', '2.5e-4'), 1);
  assert.equal(convert(-20, 'KHR', 'USD', 'KHR', '0.00025'), -1);
  assert.equal(convert(99, 'USD', 'USD', 'KHR', ''), 99);
  for (const rate of ['', '0', '-1', 'NaN', 'Infinity', '1e99']) assert.equal(convert(100, 'USD', 'KHR', 'USD', rate), null);
  assert.equal(convert(100000000001, 'USD', 'KHR', 'USD', '4000'), 4000000000040);
  assert.throws(() => convert(1.5, 'USD', 'KHR', 'USD', '4000'), /Invalid monetary/);
});
test('dashboard converts 60- and 78-place 1/4027 snapshots without dropping financial totals', () => {
  const convert = math.convertDashboardMoney;
  for (const rate of [
    '0.000248323814253786938167370250807052396324807549043953315123',
    '0.000248323814253786938167370250807052396324807549043953315122920288055624534393',
  ]) {
    assert.equal(convert(4027, 'KHR', 'USD', 'KHR', rate), 100);
    assert.equal(convert(100, 'USD', 'KHR', 'KHR', rate), 4027);
    assert.equal(convert(-4027, 'KHR', 'USD', 'KHR', rate), -100);
    assert.equal(convert(-100, 'USD', 'KHR', 'KHR', rate), -4027);
    assert.equal(convert(4027000000, 'KHR', 'USD', 'KHR', rate), 100000000);
    assert.equal(convert(100000000, 'USD', 'KHR', 'KHR', rate), 4027000000);
    const denominator = 4027n;
    const expected = Number((100000000000n * 100n + denominator / 2n) / denominator);
    assert.equal(convert(100000000000, 'KHR', 'USD', 'KHR', rate), expected);
    assert.equal(convert(4027, 'KHR', 'USD', 'KHR', rate + '1'.repeat(81 - rate.length)), null);
  }
});
test('dashboard allocates only to discount-eligible lines and preserves signed exact remainders', () => {
  const line = (subtotal, discount = 0, eligible = 1) => ({ subtotal_minor: subtotal, discount_minor: discount, allow_discount: eligible, discount_bps: null });
  const lines = [line(101), line(101), line(100, 10), line(100, 0, 0)];
  assert.deepEqual(math.allocateDashboardNet(lines, 11), [100, 101, 90, 100]);
  const reverse = lines.map(row => ({ ...row, subtotal_minor: -row.subtotal_minor, discount_minor: -row.discount_minor }));
  assert.deepEqual(math.allocateDashboardNet(reverse, -11), [-100, -101, -90, -100]);
  const converted = math.convertDashboardLines([100, 101, 90, 100], value => math.convertDashboardMoney(value, 'KHR', 'USD', 'KHR', '0.00025'));
  assert.equal(converted.reduce((a,b) => a+b, 0), 10);
  assert.equal(math.convertDashboardLines([100], () => null), null);
});
test('dashboard CSV preserves numeric negatives and protects formula-like names', () => {
  const summary = math.emptyDashboardSummary(); summary.net_minor = -125;
  const report = { meta: { currency: 'USD', generated_at: '2026-11-18T00:00:00Z', timezone: 'Asia/Phnom_Penh', from: '2026-11-18', to: '2026-11-18', incomplete_sales: 0 },
    options: { branches: [], profiles: [] }, summary, previous: null, trend: [],
    breakdowns: { products: [{ id: '1', name: '=HYPERLINK("bad")', net_minor: -125, count: 0, quantity: 1 }] },
    live: { open_count: 0, outstanding_minor: 0, occupied_tables: 0, shifts: [], incomplete_sales: 0 }, controls: { reversals: 1 } };
  const text = csv.salesDashboardCsv(report, key => key);
  assert.ok(text.startsWith('\uFEFF'));
  assert.ok(text.includes('"net","-1.25"'));
  assert.ok(text.includes('"\'=HYPERLINK(""bad"")"'));
  assert.ok(text.includes('"exportCurrency","USD"'));
});
test('dashboard VAT uses saved components and reconciles conversion, voids and legacy differences', () => {
  const bill = { tax_minor: 9, tax_1_amount: 3, tax_2_amount: 3, tax_3_amount: 3, tax_rate_bps: 1000,
    tax_rule_json: JSON.stringify({ tax_1_name: 'VAT', tax_1_rate: 10, tax_2_name: 'Service tax', tax_2_rate: 2, tax_3_name: 'Local tax', tax_3_rate: 1 }) };
  const convert = amount => math.roundRatio(BigInt(amount), 4n);
  const taxes = math.dashboardTaxes(bill, convert);
  assert.deepEqual(taxes.map(row => [row.name, row.rate, row.amount_minor]), [['VAT', 10, 1], ['Service tax', 2, 1], ['Local tax', 1, 0]]);
  assert.equal(taxes.reduce((sum, row) => sum + row.amount_minor, 0), convert(bill.tax_minor));
  const reversed = math.dashboardTaxes({ ...bill, tax_minor: -9, tax_1_amount: -3, tax_2_amount: -3, tax_3_amount: -3 }, convert);
  assert.deepEqual(reversed.map(row => row.amount_minor), [-1, -1, 0]);
  const legacy = math.dashboardTaxes({ ...bill, tax_rule_json: '{invalid', tax_minor: 12 }, convert);
  assert.equal(legacy[0].rate, 10);
  assert.deepEqual(legacy.at(-1), { name: '', rate: null, slot: null, amount_minor: 1 });
  assert.equal(legacy.reduce((sum, row) => sum + row.amount_minor, 0), 3);
  assert.deepEqual(math.dashboardTaxes(bill, () => null), []);
  assert.deepEqual(math.dashboardTaxes({ ...bill, tax_minor: 0, tax_1_amount: 0, tax_2_amount: 0, tax_3_amount: 0 }, convert), []);
});

test('dashboard English and Khmer translation keys remain complete', async () => {
  const en = JSON.parse(await readFile(resolve(root, 'apps/control/src/locales/salesDashboard.en.json'), 'utf8'));
  const km = JSON.parse(await readFile(resolve(root, 'apps/control/src/locales/salesDashboard.km.json'), 'utf8'));
  const keys = (object, prefix = '') => Object.entries(object).flatMap(([key, value]) => typeof value === 'object' ? keys(value, prefix + key + '.') : [prefix + key]).sort();
  assert.deepEqual(keys(en), keys(km));
});
