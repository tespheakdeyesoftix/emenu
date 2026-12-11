import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { effectScope, nextTick, reactive } from 'vue';

const require = createRequire(import.meta.url);
const { build } = require('esbuild');
async function bundle(entry, plugins = []) {
  const result = await build({ entryPoints: [entry], bundle: true, platform: 'node', format: 'cjs', write: false, external: ['vue'], plugins });
  const module = { exports: {} };
  new Function('require', 'module', 'exports', result.outputFiles[0].text)(require, module, module.exports);
  return module.exports;
}
const { buildProductDuplicate, defaultProductCopyFields, productDuplicateFields, readProductCopyFields } = await bundle('apps/control/src/views/product_managements/productDuplication.ts');
const { useProductDuplicateSettings } = await bundle('apps/control/src/views/product_managements/composables/useProductDuplicateSettings.ts', [{
  name: 'test-store',
  setup(build) {
    build.onResolve({ filter: /stores\/admin$/ }, () => ({ path: 'test-store', namespace: 'test-store' }));
    build.onLoad({ filter: /.*/, namespace: 'test-store' }, () => ({ contents: 'export function useAdminStore(){return globalThis.__duplicateTestStore;}', loader: 'js' }));
  },
}]);
function source() {
  return {
    draft: {
      id: 'original', createdAt: '2026-12-10', code: 'D0001', nameKm: 'Coffee', nameEn: 'Coffee', nameZh: '',
      categoryId: 'drinks', revenueGroup: 'beverages', unit: 'Cup', priceCents: 200,
      productType: 'service', serviceDurationMin: 60,
      tagIds: ['popular'], description: 'Rich coffee',
      portions: [{ id: 'small', labelKm: 'Small', priceCents: 200 }],
      modifierGroups: [{ id: 'extras', options: [{ id: 'milk', labelKm: 'Milk' }] }],
      images: [{ id: 'photo', url: '/media/coffee.png' }], primaryMediaId: 'photo', mediaIds: ['photo'], imageUrl: '/media/coffee.png',
      allowSendToKitchen: true, printerIds: ['bar'], labelPrinterIds: ['label'],
      isActive: true, allowSale: true, isAvailable: false, rating: 4.9, sortOrder: 8,
    },
    priceDrafts: { 'vip:base': '180', 'vip:small': '190', 'vip:removed-portion': '999' },
    menuIds: ['local-drinks'], description: '<p>Rich coffee</p>',
  };
}

test('default duplication clears product identity and images while retaining configured product data', () => {
  const copy = buildProductDuplicate(source(), defaultProductCopyFields());
  assert.equal(copy.draft.code, '');
  assert.equal(copy.draft.nameKm, '');
  assert.equal(copy.draft.id, undefined);
  assert.equal(copy.draft.createdAt, undefined);
  assert.equal(copy.draft.categoryId, 'drinks');
  assert.equal(copy.draft.priceCents, 200);
  assert.equal(copy.draft.productType, 'service');
  assert.equal(copy.draft.serviceDurationMin, 60);
  assert.equal(copy.draft.allowSale, true);
  assert.equal(copy.draft.isAvailable, false);
  assert.deepEqual(copy.draft.images, []);
  assert.deepEqual(copy.draft.mediaIds, []);
  assert.equal(copy.draft.primaryMediaId, '');
  assert.equal(copy.draft.imageUrl, '');
  assert.deepEqual(copy.menuIds, []);
  assert.deepEqual(copy.priceDrafts, { 'vip:base': '180', 'vip:small': '190' });
  assert.equal(copy.description, '<p>Rich coffee</p>');
});

test('copied nested data is independent and clearing fields removes dependent media, printers and portion prices', () => {
  const original = source();
  const before = structuredClone(original);
  const all = productDuplicateFields.map(field => field.key);
  const copy = buildProductDuplicate(original, all);
  copy.draft.portions[0].labelKm = 'Changed';
  copy.draft.modifierGroups[0].options[0].labelKm = 'Changed';
  copy.draft.tagIds.push('new');
  copy.draft.images[0].url = '/different.png';
  copy.draft.printerIds.push('new');
  copy.menuIds.push('new');
  copy.priceDrafts['vip:small'] = '0';
  assert.deepEqual(original, before);
  const cleared = buildProductDuplicate(original, all.filter(key => !['portions', 'images', 'kitchenPrinters', 'labelPrinterIds', 'allowSale', 'priceCents', 'description'].includes(key)));
  assert.deepEqual(cleared.priceDrafts, { 'vip:base': '180' });
  assert.equal(cleared.draft.allowSendToKitchen, false);
  assert.deepEqual(cleared.draft.printerIds, []);
  assert.deepEqual(cleared.draft.labelPrinterIds, []);
  assert.equal(cleared.draft.allowSale, false);
  assert.equal(cleared.draft.priceCents, 0);
  assert.equal(cleared.description, '');
  assert.deepEqual(cleared.draft.images, []);
});

test('image copying preserves a valid primary image and clearing all fields uses empty values', () => {
  const original = source();
  original.draft.primaryMediaId = 'missing';
  const copy = buildProductDuplicate(original, ['images']);
  assert.equal(copy.draft.primaryMediaId, 'photo');
  assert.equal(copy.draft.imageUrl, '/media/coffee.png');
  assert.deepEqual(copy.draft.mediaIds, ['photo']);
  const empty = buildProductDuplicate(original, []);
  assert.equal(empty.draft.categoryId, '');
  assert.equal(empty.draft.isActive, false);
  assert.equal(empty.draft.priceCents, 0);
  assert.deepEqual(empty.priceDrafts, {});
  assert.deepEqual(empty.menuIds, []);
});

test('stored settings handle missing, malformed, unavailable and obsolete values without losing explicit clear-all', () => {
  assert.deepEqual(readProductCopyFields({ getItem: () => null }, 'key'), defaultProductCopyFields());
  assert.deepEqual(readProductCopyFields({ getItem: () => '{invalid' }, 'key'), defaultProductCopyFields());
  assert.deepEqual(readProductCopyFields({ getItem: () => { throw Error('blocked'); } }, 'key'), defaultProductCopyFields());
  assert.deepEqual(readProductCopyFields({ getItem: () => '[]' }, 'key'), []);
  assert.deepEqual(readProductCopyFields({ getItem: () => '["code","unknown","code",1]' }, 'key'), ['code']);
});

test('settings save only to localStorage, restore on reopen, isolate accounts and businesses, and preserve saved choices on cancel or storage failure', async t => {
  const previousStorage = Object.getOwnPropertyDescriptor(globalThis, 'localStorage');
  const stored = new Map();
  let blocked = false;
  Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: {
    getItem: key => stored.get(key) ?? null,
    setItem: (key, value) => { if (blocked) throw Error('blocked'); stored.set(key, value); },
  } });
  globalThis.__duplicateTestStore = reactive({ business: { id: 'business-a' }, user: { id: 'user-a' }, request: () => { throw Error('Settings must not use API'); } });
  const scope = effectScope();
  t.after(() => {
    scope.stop();
    delete globalThis.__duplicateTestStore;
    if (previousStorage) Object.defineProperty(globalThis, 'localStorage', previousStorage);
    else delete globalThis.localStorage;
  });
  const settings = scope.run(useProductDuplicateSettings);
  settings.show(); settings.setAll(false); settings.toggle('unit', true); settings.save();
  assert.equal(settings.open.value, false);
  assert.deepEqual(settings.copyFields.value, ['unit']);
  assert.equal(stored.get('product-duplicate-settings-v1:business-a:user-a'), '["unit"]');
  const restored = scope.run(useProductDuplicateSettings);
  assert.deepEqual(restored.copyFields.value, ['unit']);
  settings.show(); settings.toggle('code', true); settings.open.value = false; settings.show();
  assert.deepEqual(settings.draftFields.value, ['unit']);
  blocked = true; settings.setAll(false); settings.save();
  assert.equal(settings.storageError.value, true);
  assert.equal(settings.open.value, true);
  assert.deepEqual(settings.copyFields.value, ['unit']);
  blocked = false;
  globalThis.__duplicateTestStore.user.id = 'user-b'; await nextTick();
  assert.deepEqual(settings.copyFields.value, defaultProductCopyFields());
  settings.show(); settings.setAll(false); settings.save();
  assert.equal(stored.get('product-duplicate-settings-v1:business-a:user-b'), '[]');
  globalThis.__duplicateTestStore.business.id = 'business-b'; await nextTick();
  assert.deepEqual(settings.copyFields.value, defaultProductCopyFields());
  globalThis.__duplicateTestStore.business.id = 'business-a';
  globalThis.__duplicateTestStore.user.id = 'user-a'; await nextTick();
  assert.deepEqual(settings.copyFields.value, ['unit']);
});
