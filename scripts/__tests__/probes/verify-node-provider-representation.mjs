import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {cpSync,mkdirSync,mkdtempSync,readFileSync,readdirSync,writeFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {join, resolve} from 'node:path';
import {readArtifactEvidence} from '../../bootstrap-semantic-evidence.mjs';
const [addon, frozenInput, mode] = process.argv.slice(2);
const modes = ['selected', 'optimized', 'default', 'missing', 'address', 'ordinary', 'wrong-selected', 'ambiguous-type', 'unrelated'];
assert.ok(addon && frozenInput && modes.includes(mode),
    'Usage: node verify-node-provider-representation.mjs <compiler addon> <frozen input> <' + modes.join('|') + '>');
const require = createRequire(import.meta.url);
const base = fileURLToPath(new URL('../../../.cache/bootstrap/', import.meta.url));
const compiler = require(resolve(addon));
const target = 'x86_64-pc-windows-msvc';
const dir=mkdtempSync(join(base,'provider-representation-'));
console.log(dir,mode);
const root=join(dir,'input'), app=join(root,'probe'), out=join(dir,'delivery');
cpSync(resolve(frozenInput),root,{recursive:true});
mkdirSync(join(app,'source'),{recursive:true}); mkdirSync(out);
writeFileSync(join(app,'legion.von'),JSON.stringify({name:'sample',product:'sample',artifact:'library',host_abi:'node-api',version:'workspace',dependencies:{std:{version:'workspace'}},build:[{target}]}));
const inactive=['default','missing','wrong-selected'].includes(mode);
const ordinary=mode==='ordinary';
const selected=['selected','optimized'].includes(mode);
const header=[
 'namespace sample;', 'using std.primitive;',
 '[host_contract] structure Packet { first:i64'+(selected?'':', second:i64')+' }',
 (mode==='unrelated'?'':'[host_provider(sample::Packet)] [when(system = "'+(inactive?'linux':'windows')+'")] ')+'private structure Alternative { other:i64, extra:i64 }',
 ...(mode==='wrong-selected'||mode==='ambiguous-type'?['[host_provider(sample::Packet)] [when(system = "windows")] private structure Other { same_width:i64, conflicting:i64 }']:[]),
 '[host_contract] micro inspect(value:Packet, sentinel:i64)->i64',
 (ordinary?'':'[host_provider(sample::inspect)] ')+'private micro read_alternative(value:Alternative, sentinel:i64)->i64 { '+(inactive?'return deliberately_missing':'if sentinel != 93 { return -301 }; return value.extra')+' }',
 ...(mode==='default'?['[host_provider(sample::inspect)] [when(system = "windows")] private micro read_default(value:Packet, sentinel:i64)->i64 { if sentinel != 93 { return -302 }; return value.second }']:[]),
 '[c("kernel32", "LocalAlloc")] private micro reserve(flags:u32, size:usize):◆u8',
 '[c("kernel32", "LocalFree")] private micro release(base:◆u8):◆u8',
 'structure Raw { first:i64, second:i64, guard:i64 }',
 '[export] micro probe(x:i64,y:i64)->i64 {',
 ' let a:◆u8 = reserve(64_u32,24_usize)',
 ' if (a as usize) == 0 { return -201 }',
 ' let raw:◆Raw = a as ◆Raw',
 ' raw.◆ = Raw { first:x, second:y, guard:7_i64 }',
 ' let read:◆Packet = a as ◆Packet',
 ' let packet:Packet = read.◇',
 ...(mode==='address'?[' let invoke = inspect',' let result:i64 = invoke(packet,93)']:[' let result:i64 = '+(ordinary?'read_alternative':'inspect')+'(packet,93)']),
 ' let free:◆u8 = release(a)',
 ' if (free as usize) != 0 { return -202 }',
 ' return result',
 '}',
];
writeFileSync(join(app,'source/main.v'),header.join('\n'));
const options={buildHost:target,verbose:true};
if(mode==='optimized') options.languageOptions={'valkyrie.evaluation_budget':'1000'};
const rc=compiler.buildProject(app,'node',out,JSON.stringify(options));
const receipt=readFileSync(join(out,target,'backend-result.txt'),'utf8');
const artifacts=readdirSync(out,{recursive:true}).filter(x=>x.endsWith('.node'));
if (['default','selected','optimized'].includes(mode)) {
 assert.equal(rc,0n,receipt);
 assert.equal(artifacts.length,1);
 const evidence=readArtifactEvidence(receipt,target,'node-api');
 const witnessed=evidence.bindings.filter(([,value])=>value.startsWith('represented-body:'));
 assert.equal(witnessed.length, selected ? 1 : 0);
 if(witnessed.length) console.log('resolved representation',witnessed[0]);
 const {probe}=require(join(out,artifacts[0]));
 for(const [x,y] of [[11n,42n],[17n,-1n],[9223372036854775807n,-9223372036854775808n]]) assert.equal(probe(x,y),y);
} else {
 assert.equal(rc,1n,receipt);
 assert.equal(artifacts.length,0);
 if(mode==='missing') assert.match(receipt,/diagnostic.code: valkyrie.target.missing_provider/);
 if(mode==='wrong-selected') assert.match(receipt,/diagnostic.code: valkyrie.target.missing_provider/);
 if(mode==='ambiguous-type') assert.match(receipt,/diagnostic.code: valkyrie.target.ambiguous_type_provider/);
 if(mode==='unrelated') assert.match(receipt,/diagnostic.code: valkyrie.typecheck.provider_signature/);
 if(mode==='address') assert.match(receipt,/diagnostic.code: valkyrie.target.unsupported_provider_representation_use/);
 if(mode==='ordinary') assert.match(receipt,/diagnostic.code: valkyrie.typecheck.call_args/);
}
console.log(mode,'passed');
