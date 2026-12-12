import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {reactive,effectScope,nextTick} from 'vue';
const require=createRequire(import.meta.url);
const {buildSync}=require('esbuild');
const bundled=buildSync({entryPoints:['apps/control/src/composables/useAutocompleteSearch.ts'],bundle:true,platform:'node',format:'cjs',write:false,external:['vue']});
const module={exports:{}};
new Function('require','module','exports',bundled.outputFiles[0].text)(require,module,module.exports);
const {useAutocompleteSearch}=module.exports;
function fixture(t,changes={}){
  t.mock.timers.enable({apis:['setTimeout']});
  const props=reactive({options:[{label:'Alpha',value:'a'},{label:'Beta',value:'b'},{label:'Gamma',value:'c'}],modelValue:null,debounce:1000,trigger:'button',...changes});
  const scope=effectScope(),queries=[],models=[];
  const state=scope.run(()=>useAutocompleteSearch(props,{query:value=>{queries.push(value);props.query=value;},model:value=>{models.push(value);props.modelValue=value;},open:value=>props.open=value}));
  t.after(()=>scope.stop());return {props,state,queries,models,scope};
}
test('autocomplete keeps typing immediate but filters and emits only the final search after one second',async t=>{
  const {state,queries}=fixture(t);state.setOpen(true);state.search('B');
  assert.equal(state.rawQuery.value,'B');assert.equal(state.pending.value,true);assert.equal(state.filteredOptions.value.length,3);
  t.mock.timers.tick(900);state.search('Gam');t.mock.timers.tick(999);assert.deepEqual(queries,[]);
  t.mock.timers.tick(1);await nextTick();assert.deepEqual(queries,['Gam']);assert.equal(state.pending.value,false);assert.deepEqual(state.filteredOptions.value.map(o=>o.value),['c']);
});
test('selection is immediate and closing or disposal cancels queued searches',async t=>{
  const {state,queries,models,scope}=fixture(t);state.setOpen(true);state.search('Be');state.select('b');await nextTick();assert.deepEqual(models,['b']);
  t.mock.timers.tick(1000);assert.deepEqual(queries,[]);
  state.search('Ga');state.setOpen(false);t.mock.timers.tick(1000);assert.deepEqual(queries,[]);
  state.setOpen(true);state.search('Al');scope.stop();t.mock.timers.tick(1000);assert.deepEqual(queries,[]);
});
test('server autocomplete debounces once while retaining backend ranking and supports an external reset',async t=>{
  const {state,props,queries}=fixture(t,{filterable:false});state.setOpen(true);state.search('not-a-local-label');t.mock.timers.tick(1000);await nextTick();
  assert.deepEqual(queries,['not-a-local-label']);assert.equal(state.filteredOptions.value.length,3);
  props.query='';await nextTick();assert.equal(state.rawQuery.value,'');assert.equal(state.filteredOptions.value.length,3);
});

test('shift autocomplete waits 750ms after the final keystroke before requesting server results', async t => {
  const {state,queries}=fixture(t,{debounce:750,filterable:false});
  state.setOpen(true);state.search('SH-0');t.mock.timers.tick(500);
  state.search('SH-0019');t.mock.timers.tick(749);assert.deepEqual(queries,[]);
  t.mock.timers.tick(1);await nextTick();assert.deepEqual(queries,['SH-0019']);
  state.search('SH-0020');state.setOpen(false);t.mock.timers.tick(750);
  assert.deepEqual(queries,['SH-0019']);
});
test('local search retains group metadata, Unicode labels and the current selection label',async t=>{
  const {state}=fixture(t,{modelValue:'a',options:[{group:'Products',options:[{label:'Alpha',value:'a'},{label:'កាហ្វេ',value:'coffee'},{label:'Beta',value:'b'}]}]});state.setOpen(true);state.search('កាហ្វេ');t.mock.timers.tick(1000);await nextTick();
  assert.equal(state.filteredOptions.value[0].group,'Products');assert.deepEqual(state.filteredOptions.value[0].options.map(o=>o.value),['a','coffee']);
});
