// Regenerate the regression fixture with Admin Control's actual YAML compiler.
// Runtime POS continues to consume compiled JSON, never YAML.
const { buildSync } = require('esbuild');
const { resolve } = require('node:path');
const result = buildSync({
  stdin: { contents: `
    import { compileDesign } from '../control/receiptDesign';
    import { readFileSync, writeFileSync } from 'node:fs';
    const source = readFileSync('test/fixtures/receipt_html_preview.yaml', 'utf8');
    writeFileSync('test/fixtures/receipt_html_preview.json', JSON.stringify(compileDesign(source, 'pos_receipt'), null, 2) + '\\n');
  `, resolveDir: resolve('.') },
  bundle: true, platform: 'node', format: 'cjs', write: false,
});
new Function('require', result.outputFiles[0].text)(require);
