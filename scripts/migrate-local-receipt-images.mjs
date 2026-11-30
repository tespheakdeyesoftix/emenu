// Local-only conversion of embedded receipt images to persisted R2 media.
// Defaults to reporting only. No remote option is supported.
import {createHash} from 'node:crypto';
import {createRequire} from 'node:module';
import {readFile} from 'node:fs/promises';
import {dirname,join} from 'node:path';
import {fileURLToPath} from 'node:url';
const root=dirname(dirname(fileURLToPath(import.meta.url))),cwd=join(root,'apps/control');
const flags=new Set(process.argv.slice(2));
if([...flags].some(flag=>!['--local','--apply'].includes(flag))||!flags.has('--local'))throw new Error('Use --local to inspect, or --local --apply to convert. Remote migration is not supported.');
const config=await readFile(join(cwd,'wrangler.toml'),'utf8');
const database=config.match(/database_id\s*=\s*"([^"]+)"/)?.[1],bucket=config.match(/bucket_name\s*=\s*"([^"]+)"/)?.[1];
if(!database||!bucket)throw new Error('Local database or media binding is missing.');
const require=createRequire(join(root,'package.json')),{Miniflare,convertV4MiniflareOptions}=require('miniflare');
const runtime=new Miniflare(convertV4MiniflareOptions({cf:false,resourcePersistencePath:join(cwd,'.wrangler/state/v3'),workers:[{
  name:'receipt-image-local-migration',modules:true,script:'export default {fetch(){return new Response(null,{status:404})}}',compatibilityDate:'2026-09-01',d1Databases:{DB:database},r2Buckets:{MEDIA:bucket},
}]}));
try {
const db=await runtime.getD1Database('DB','receipt-image-local-migration'),media=await runtime.getR2Bucket('MEDIA','receipt-image-local-migration');
const result=[await db.prepare("SELECT id,business_id,config_json,pending_config_json FROM pos_profiles WHERE config_json LIKE '%_png%' OR pending_config_json LIKE '%_png%'").all()];
const rows=result.flatMap(block=>block.results??[]),images=new Map(),plans=[];
const hash=value=>createHash('sha256').update(value).digest('hex');
function convertReceipt(receipt,business){
  const next={...receipt};
  for(const [legacy,url,maxEdge] of [['logo_png','logo_url',192],['bank_qr_png','bank_qr_url',512]]){
    if(next[legacy]!=null){
      if(typeof next[legacy]!=='string'||!/^[A-Za-z0-9+/]*={0,2}$/.test(next[legacy]))throw new Error('Invalid receipt image encoding. No profile changes were made.');
      const bytes=Buffer.from(next[legacy],'base64');
      if(bytes.length<57||bytes.length>163840||bytes.readUInt32BE(0)!==0x89504e47||bytes.readUInt32BE(4)!==0x0d0a1a0a||bytes.readUInt32BE(12)!==0x49484452||bytes.readUInt32BE(bytes.length-8)!==0x49454e44||
        [bytes.readUInt32BE(16),bytes.readUInt32BE(20)].some(edge=>edge<1||edge>maxEdge))throw new Error('Invalid receipt PNG. No profile changes were made.');
      const digest=hash(business+':'+hash(bytes)),id='rimg_'+digest,key=business+'/receipt-images/'+digest+'.png';
      images.set(id,{id,key,business,bytes});next[url]='/media/'+id;
    }
    delete next[legacy];
  }
  if(Array.isArray(next.variants))next.variants=next.variants.map(variant=>convertReceipt(variant,business));
  return next;
}
function convert(value,business){if(value==null)return null;const config=JSON.parse(value);if(!config.pos_receipt)return value;config.pos_receipt=convertReceipt(config.pos_receipt,business);return JSON.stringify(config);}
for(const row of rows){const active=convert(row.config_json,row.business_id),pending=convert(row.pending_config_json,row.business_id);if(active!==row.config_json||pending!==row.pending_config_json)plans.push({...row,active,pending});}
console.log(JSON.stringify({mode:flags.has('--apply')?'apply-local':'read-only',profiles:plans.length,unique_images:images.size,profiles_before_bytes:plans.reduce((sum,row)=>sum+Buffer.byteLength(row.config_json)+Buffer.byteLength(row.pending_config_json??''),0),profiles_after_bytes:plans.reduce((sum,row)=>sum+Buffer.byteLength(row.active)+Buffer.byteLength(row.pending??''),0)}));
if(flags.has('--apply')&&plans.length){
const statements=[];
for(const image of images.values()){
  await media.put(image.key,image.bytes,{httpMetadata:{contentType:'image/png'}});
  statements.push(db.prepare("INSERT INTO media(id,business_id,object_key,filename,content_type,size_bytes) VALUES(?,?,?,'receipt-image.png','image/png',?) ON CONFLICT(id) DO NOTHING").bind(image.id,image.business,image.key,image.bytes.length));
}
for(const plan of plans)statements.push(db.prepare('UPDATE pos_profiles SET config_json=?,pending_config_json=?,version=version+1 WHERE id=? AND business_id=? AND config_json=? AND pending_config_json IS ?').bind(plan.active,plan.pending,plan.id,plan.business_id,plan.config_json,plan.pending_config_json));
const applied=await db.batch(statements);
console.log(JSON.stringify({local_only:true,statements:applied.length,profiles_changed:applied.slice(images.size).reduce((sum,row)=>sum+(row.meta?.changes??0),0)}));
}
}finally{await runtime.dispose();}
