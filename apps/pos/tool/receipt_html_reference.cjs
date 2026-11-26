// Render Admin Control's real Vue block component with the same regression data.
// Run after `flutter test test/receipt_html_layout_test.dart` (writes sample logo).
const { build } = require('esbuild');
const { parse, compileScript } = require('@vue/compiler-sfc');
const { readFileSync, writeFileSync } = require('node:fs');
const { resolve } = require('node:path');

(async () => {
  const result = await build({
    stdin: { contents: `
      import { createSSRApp, h } from 'vue';
      import { renderToString } from '@vue/server-renderer';
      import Block from '../control/src/components/ReceiptDesignBlock.vue';
      import { receiptFieldFormatter } from '../control/src/receiptDisplay';
      import { readFileSync, writeFileSync } from 'node:fs';
      async function run() {
        const layout = JSON.parse(readFileSync('test/fixtures/receipt_html_preview.json', 'utf8'));
        const values = {
          'business.name_km': 'ហាងកាហ្វេអង្គរ', 'business.name_en': 'Angkor Café',
          'business.contact': 'Phnom Penh · 012 000 000', 'business.vattin': 'SAMPLE-001',
          'business.timezone': 'Asia/Phnom_Penh', 'bill.number': 'INV-1042',
          'bill.table': 'A12', 'bill.date': '24 Nov · 14:30', 'bill.cashier': 'Dara',
          'sale.currency': 'USD', 'sale.secondary_exchange_rate': '4000',
          'sale.subtotal': '$5.00', 'sale.tax': '$0.50', 'sale.total': '$5.50',
        };
        const items = [
          {code: 'C01', name: 'កាហ្វេទឹកដោះគោ', portion: 'Normal', modifiers: 'Oat milk',
            note: 'Less ice', quantity: '2', price: '2.50', amount: '5.00'},
          {code: 'T02', name: 'តែបៃតង', portion: 'Large', quantity: '1', price: '0.00', amount: '0.00'},
        ];
        const logo = 'data:image/png;base64,' + readFileSync('build/receipt-html-preview/logo.png').toString('base64');
        const props = { values, items, payments: [], voided: [], logo, formatField: receiptFieldFormatter(values, layout) };
        const app = createSSRApp({render: () => h('article', {}, layout.blocks.map(block => h(Block, {...props, block})))});
        const content = await renderToString(app);
        const font = readFileSync('../../shared/fonts/noto-sans-khmer-v29.woff2').toString('base64');
        const css = readFileSync('tool/receipt_html_reference.css', 'utf8').replace('FONT_DATA', font);
        writeFileSync('build/receipt-html-preview/reference.html', '<!doctype html><meta charset="UTF-8"><style>' + css + '</style>' + content);
      }
      run().catch(error => { console.error(error); process.exitCode = 1; });
    `, resolveDir: resolve('.') },
    bundle: true, platform: 'node', format: 'cjs', write: false, packages: 'external',
    plugins: [{name: 'vue', setup(builder) {
      builder.onLoad({filter: /\.vue$/}, ({path}) => {
        const {descriptor} = parse(readFileSync(path, 'utf8'), {filename: path});
        return {contents: compileScript(descriptor, {id: 'receipt-reference', inlineTemplate: true}).content,
          loader: 'ts', resolveDir: resolve(path, '..')};
      });
    }}],
  });
  new Function('require', result.outputFiles[0].text)(require);
})();
