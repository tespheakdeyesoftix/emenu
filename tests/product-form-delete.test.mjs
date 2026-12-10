import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { test } from 'node:test';
const require = createRequire(import.meta.url);
const { build } = require('esbuild');
const result = await build({
  entryPoints: ['apps/control/src/views/product_managements/composables/useProductFormDelete.ts'],
  bundle: true, platform: 'node', format: 'cjs', write: false, external: ['vue'],
  plugins: [{ name: 'test-dependencies', setup(build) {
    build.onResolve({ filter: /stores\/admin$|^vue-i18n$/ }, args => ({ path: args.path, namespace: 'mock' }));
    build.onLoad({ filter: /.*/, namespace: 'mock' }, args => ({ loader: 'js', contents: args.path === 'vue-i18n'
      ? 'export function useI18n(){return {t:key=>key};}'
      : 'export function useAdminStore(){return globalThis.__productDeleteStore;}' }));
  } }],
});
const module = { exports: {} };
new Function('require', 'module', 'exports', result.outputFiles[0].text)(require, module, module.exports);
const { useProductFormDelete } = module.exports;
function fixture(t, request) {
  const state = { id: 'product-a', blocked: false, deleted: 0 }, calls = [];
  const store = {
    isReadOnly: false,
    products: [{ id: 'product-a' }, { id: 'other' }],
    recentProducts: [{ id: 'product-a' }],
    priceEntries: [{ productId: 'product-a' }, { productId: 'other' }],
    dashboardCounts: { products: 2 },
    notify: () => {},
    request: async (path, options) => { calls.push({ path, ...options }); return request(); },
  };
  globalThis.__productDeleteStore = store;
  t.after(() => { delete globalThis.__productDeleteStore; });
  const action = useProductFormDelete(() => ({ id: state.id, name: 'Coffee' }), () => state.blocked, () => state.deleted++);
  return { state, store, calls, action };
}
for (const kind of ['deletedIds', 'softDeletedIds']) {
  test(`product form confirms one product, accepts ${kind} and refreshes cached data only after success`, async t => {
    const { action, calls, store, state } = fixture(t, () => ({ deletedIds: [], softDeletedIds: [], [kind]: ['product-a'] }));
    await action.submit(); assert.equal(calls.length, 0);
    action.show(); assert.equal(action.target.value.name, 'Coffee');
    await action.submit();
    assert.equal(calls.length, 1);
    assert.equal(calls[0].path, '/api/admin/products/bulk-actions');
    assert.equal(calls[0].method, 'POST');
    assert.deepEqual(JSON.parse(calls[0].body), { action: 'delete', productIds: ['product-a'] });
    assert.deepEqual(store.products, [{ id: 'other' }]);
    assert.deepEqual(store.recentProducts, []);
    assert.deepEqual(store.priceEntries, [{ productId: 'other' }]);
    assert.equal(store.dashboardCounts.products, 1);
    assert.equal(state.deleted, 1); assert.equal(action.open.value, false);
  });
}
test('new drafts, readonly access, competing saves, cancellation and a changed product cannot trigger deletion', async t => {
  const { action, calls, state, store } = fixture(t, () => ({ deletedIds: ['product-a'], softDeletedIds: [] }));
  state.id = ''; action.show(); assert.equal(action.open.value, false);
  state.id = 'product-a'; store.isReadOnly = true; action.show(); assert.equal(action.open.value, false);
  store.isReadOnly = false; state.blocked = true; action.show(); assert.equal(action.open.value, false);
  state.blocked = false; action.show(); action.close(); await action.submit();
  action.show(); state.id = 'other'; await action.submit();
  state.id = 'product-a'; store.isReadOnly = true; await action.submit();
  assert.equal(calls.length, 0); assert.equal(state.deleted, 0);
});
test('failures keep the product and confirmation available, while duplicate submissions are blocked', async t => {
  let reject;
  const { action, calls, state, store } = fixture(t, () => new Promise((_, fail) => { reject = fail; }));
  action.show(); const pending = action.submit();
  await action.submit(); action.close();
  assert.equal(action.busy.value, true); assert.equal(action.open.value, true); assert.equal(calls.length, 1);
  reject(Error('Server rejected deletion')); await pending;
  assert.equal(action.error.value, 'Server rejected deletion');
  assert.equal(action.busy.value, false); assert.equal(action.open.value, true);
  assert.equal(store.products.length, 2); assert.equal(state.deleted, 0);
});
