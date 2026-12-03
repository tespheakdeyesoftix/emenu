// Canonical appearance controls shared by the Flutter editor and Worker validator.
// Run `node scripts/generate-customer-display-appearance.mjs` after editing.
import {readFileSync, writeFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
const fields = {};
const add = (group, kind, key, label, value, extra = {}) => { fields[key] = {group, kind, label, value, ...extra}; };
const color = (key, label, value) => add('colors', 'color', key, label, value);
for (const [key, label, value] of [
  ['background', 'Screen background', '#F6F5EF'], ['surface', 'Card background', '#FFFFFF'],
  ['primary', 'Primary / total background', '#124D42'], ['on_primary', 'Text on primary', '#FFFFFF'],
  ['text', 'Main text', '#16382F'], ['muted', 'Secondary text', '#6A7B72'],
  ['accent', 'Accent / welcome icon', '#E6C784'], ['border', 'Borders and separators', '#E5E7EB'],
  ['promotion_start', 'Welcome background', '#124D42'], ['promotion_end', 'Welcome gradient end', '#082B26'],
  ['promotion_text', 'Welcome text', '#FFFFFF'], ['success', 'Success icon', '#124D42'],
  ['success_background', 'Success icon background', '#E5F2EA'],
  ['quantity_background', 'Quantity badge background', '#F6F5EF'], ['alternate_row', 'Alternate row background', '#F3F6F4'],
]) color(key, label, value);
const fonts = {auto:'Follow language', system:'System sans serif', noto_sans:'Noto Sans', noto_khmer:'Noto Sans Khmer', battambang:'Battambang', arimo:'Arimo', moul:'Moul'};
add('fonts', 'choice', 'body_font', 'Body font', 'auto', {choices:fonts});
add('fonts', 'choice', 'heading_font', 'Heading font', 'auto', {choices:fonts});
add('fonts', 'choice', 'body_weight', 'Body font weight', '400', {choices:{'300':'Light','400':'Regular','500':'Medium','600':'Semibold','700':'Bold','800':'Extra bold'}});
add('fonts', 'choice', 'heading_weight', 'Heading font weight', '700', {choices:{'400':'Regular','500':'Medium','600':'Semibold','700':'Bold','800':'Extra bold','900':'Black'}});
const num = (group,key,label,value,min,max,step=1,unit='px') => add(group,'number',key,label,value,{min,max,step,unit});
num('fonts','font_scale','Overall text scale',1,.7,1.8,.05,'×');
num('fonts','line_height','Text line height',1.4,1,2,.05,'×');
num('fonts','letter_spacing','Letter spacing',0,0,3,.1,'px');
for (const [key,label,value,min,max] of [
  ['business_size','Business name',24,12,54], ['heading_size','Order heading',32,16,72],
  ['body_size','Body / instructions',18,10,36], ['item_size','Product name',20,12,44],
  ['detail_size','Modifiers / portions',14,9,32], ['quantity_size','Quantity',16,10,36],
  ['price_size','Line prices',20,12,48], ['summary_label_size','Summary labels',16,10,36],
  ['summary_value_size','Summary amounts',18,12,48], ['total_label_size','Total label',22,12,48],
  ['total_amount_size','Order total amount',38,18,96], ['welcome_title_size','Welcome title',38,18,96],
  ['welcome_subtitle_size','Welcome subtitle',18,10,44], ['payment_title_size','Payment heading',32,16,72],
  ['payment_amount_size','Payment amount',44,20,108], ['bank_name_size','Bank name',20,12,48],
  ['success_title_size','Thank-you heading',44,20,96],
]) num('sizes',key,label,value,min,max);
for (const [key,label,value,min,max] of [
  ['screen_padding','Screen padding',32,0,64], ['card_padding','Card padding',28,8,64],
  ['gap','Panel spacing',28,4,64], ['row_spacing','Order row spacing',22,0,48],
  ['radius','Corner radius',28,0,64], ['border_width','Border thickness',0,0,4],
  ['shadow','Card shadow',0,0,24], ['logo_size','Logo size',48,24,128],
  ['welcome_icon_size','Welcome icon size',64,24,128], ['success_icon_size','Success icon size',56,24,128],
  ['qr_size','Maximum QR size',320,160,520], ['qr_margin','White QR margin',20,12,48],
  ['payment_card_width','Payment card width',620,360,1000], ['success_card_width','Thank-you card width',640,360,1000],
  ['split_min_width','Split layout minimum width',1100,800,1800],
]) num('layout',key,label,value,min,max);
num('layout','order_width_percent','Order column width',55,35,75,1,'%');
add('layout','choice','order_position','Order column position','right',{choices:{left:'Left',right:'Right'}});
add('layout','choice','header_alignment','Business name alignment','left',{choices:{left:'Left',center:'Center',right:'Right'}});
add('layout','choice','message_alignment','Welcome / payment / success alignment','center',{choices:{left:'Left',center:'Center',right:'Right'}});
add('layout','choice','welcome_icon','Welcome symbol','cafe',{choices:{cafe:'Coffee cup',restaurant:'Restaurant',shopping_bag:'Shopping bag',heart:'Heart',star:'Star'}});
for (const [key,label,value] of [
  ['show_header','Show header',true], ['show_logo','Show business logo',true], ['show_business_name','Show business name',true],
  ['show_header_badge','Show header symbol',true], ['show_welcome_icon','Show welcome symbol',true],
  ['show_order_subtitle','Show order subtitle',true], ['show_modifiers','Show modifiers / portions',true],
  ['show_quantities','Show quantities',true], ['show_prices','Show line prices',true],
  ['show_subtotal','Show subtotal',true], ['show_discount','Show savings',true], ['show_tax','Show tax',true],
  ['show_received','Show received amounts',true], ['show_change','Show change',true],
  ['show_success_icon','Show success symbol',true], ['show_success_progress','Show thank-you countdown',true],
  ['show_slide_dots','Show slideshow indicators',true], ['alternate_rows','Alternate row backgrounds',false],
  ['promotion_gradient','Use welcome gradient',true],
]) add('visibility','boolean',key,label,value);
add('images','url','logo_url','Custom logo URL','');
add('images','url','background_image_url','Screen background image URL','');
add('images','choice','background_image_fit','Background image fit','cover',{choices:{cover:'Fill screen',contain:'Complete image'}});
add('images','choice','video_fit','Video fit','contain',{choices:{cover:'Fill promotion area',contain:'Complete video'}});
num('images','background_image_opacity','Background image opacity',.2,0,1,.05,'×');
for (const [key,label] of [
  ['welcome','Welcome title'],['welcome_hint','Welcome subtitle'],['order','Order heading'],['order_hint','Order subtitle'],
  ['scan','Payment heading'],['scan_hint','Payment instructions'],['thank_you','Thank-you heading'],['thank_you_hint','Thank-you message'],
  ['total','Total label'],['subtotal','Subtotal label'],['discount','Savings label'],['tax','Tax label'],
  ['paid','Payment complete label'],['received','Received label'],['change','Change label'],
]) add('messages','text','message_'+key,label,'',{maxLength:300});
num('motion','transition_ms','Screen transition duration',320,0,1200,20,'ms');
num('motion','slide_transition_ms','Slideshow transition duration',700,0,2000,50,'ms');
const presets = {
  garden:{label:'Garden',colors:{}},
  midnight:{label:'Midnight',colors:{background:'#0B1220',surface:'#172235',primary:'#7DD3FC',on_primary:'#082032',text:'#F1F5F9',muted:'#A8B8CF',border:'#334155',promotion_start:'#172A46',promotion_end:'#080F1D',promotion_text:'#F1F5F9',accent:'#7DD3FC',success:'#67E8B6',success_background:'#153B32',quantity_background:'#243449',alternate_row:'#1E2D42'}},
  ocean:{label:'Ocean',colors:{background:'#F0F7FF',primary:'#155E9D',text:'#12364F',muted:'#607E92',accent:'#9FE5F3',promotion_start:'#155E9D',promotion_end:'#083959',success:'#155E9D',quantity_background:'#E6F3FC',alternate_row:'#F0F7FF'}},
  sunset:{label:'Sunset',colors:{background:'#FFF6EE',primary:'#A84326',text:'#512B22',muted:'#8D6B5D',accent:'#FFD48A',promotion_start:'#AD492A',promotion_end:'#61291D',success:'#A84326',quantity_background:'#FFF0DF',alternate_row:'#FFF8F1'}},
  royal:{label:'Royal',colors:{background:'#F6F3FF',primary:'#614399',text:'#34214E',muted:'#7D7094',accent:'#E8D29B',promotion_start:'#614399',promotion_end:'#2E1D50',success:'#614399',quantity_background:'#EEE8F8',alternate_row:'#F7F3FD'}},
  minimal:{label:'Minimal',colors:{background:'#F5F5F5',primary:'#212121',text:'#212121',muted:'#666666',border:'#DDDDDD',promotion_start:'#333333',promotion_end:'#161616',accent:'#D4D4D4',success:'#212121',quantity_background:'#EEEEEE',alternate_row:'#F7F7F7'}},
};
const header = '// Generated by scripts/generate-customer-display-appearance.mjs. Do not edit.\n';
const dart = value => JSON.stringify(value,null,2).replaceAll('$','\\$');
const root = new URL('../',import.meta.url);
const outputs = [
  ['shared/customerDisplayAppearance.ts', header + `export type AppearanceField = {group:string;kind:'color'|'choice'|'number'|'boolean'|'url'|'text';label:string;value:string|number|boolean;choices?:Record<string,string>;min?:number;max?:number;step?:number;unit?:string;maxLength?:number};\nexport const customerDisplayAppearanceFields: Record<string,AppearanceField> = ${JSON.stringify(fields,null,2)};\nexport const customerDisplayAppearancePresets = ${JSON.stringify(presets,null,2)};\n`],
  ['apps/pos/lib/features/customer_display/customer_display_appearance_fields.dart', header + `// dart format off\nconst customerDisplayAppearanceFields = <String, Map<String, dynamic>>${dart(fields)};\nconst customerDisplayAppearancePresets = <String, Map<String, dynamic>>${dart(presets)};\n`],
];
for (const [path, content] of outputs) {
  const target = fileURLToPath(new URL(path,root));
  if (process.argv.includes('--check')) {
    if (readFileSync(target,'utf8') !== content) throw Error(`Regenerate ${path}`);
  } else writeFileSync(target,content);
}
