import assert from 'node:assert/strict';
import {mkdirSync,mkdtempSync,writeFileSync,readdirSync} from 'node:fs';
import {createRequire} from 'node:module';
import {join, resolve} from 'node:path';
import {tmpdir} from 'node:os';
const req=createRequire(import.meta.url);
assert.ok(process.argv[2], 'Usage: node verify-node-call-boundaries.mjs <compiler addon>');
const compiler=req(resolve(process.argv[2]));
const root=mkdtempSync(join(tmpdir(), 'vk-call-contract-fixture-'));
console.log(root);
const cases=[
 ['unsupported_import','[c("kernel32.dll", "GetCurrentProcessId")]\nmicro pid() -> f64\n[export]\nmicro probe() -> i64 { pid(); return 0 }',null],

 ['direct', 'micro pick(value: i64) -> i64 { return value }\n[export]\nmicro probe() -> i64 { return pick(73) }',73],
 ['indirect','[export]\nmicro probe() -> i64 { let pick = micro(value: i64) -> i64 { return value }; return pick(73) }',73],
 ['higher_order', 'micro apply(callback: micro(i64,i64)->i64, x:i64, y:i64)->i64 { return callback(x,y) }\nmicro second(x:i64,y:i64)->i64 { return y }\n[export]\nmicro probe()->i64 { return apply(second,17,73) }',73],
 ['indirect_stack', '[export]\nmicro probe()->i64 { let pick = micro(a:i64,b:i64,c:i64,d:i64,e:i64)->i64 { return e }; return pick(1,2,3,4,73) }',73],
 ['shadow', '[export]\nmicro probe()->i64 { let x:i64 = 73; if true { let x:i64 = 17; x }; return x }',73],
 ['hidden_by_value', 'micro pick(x:i64)->i64 { return x }\n[export]\nmicro probe()->i64 { let pick:i64 = 17; return pick(73) }',null],
 ['integer','[export]\nmicro probe() -> i64 { return 0x49 }',73],
 ['u64_bits','[export]\nmicro probe() -> i64 { let bits: u64 = 0xffffffffffffffff; return bits as i64 }',-1],
 ['undeclared_equality','[export]\nmicro probe() -> i64 { let bits: u64 = 0xffffffffffffffff; if bits == 0xffffffffffffffff { return 73 }; return 0 }',null],
 ['invalid_integer','[export]\nmicro probe() -> i64 { return 18446744073709551616 }',null],
 ['native_import','[c("kernel32.dll", "GetCurrentProcessId")]\nmicro pid() -> u32\n[export]\nmicro probe() -> i64 { return pid() as i64 }',process.pid],
 ['malformed_import','[c("kernel32.dll")]\nmicro pid() -> u32\n[export]\nmicro probe() -> i64 { return pid() as i64 }',null],
];
let failure=false;
for(const [name,source,expected] of cases) {
 try {
  const dir=join(root,name); const out=join(dir,'out'); mkdirSync(join(dir,'source'),{recursive:true}); mkdirSync(out);
  writeFileSync(join(dir,'legion.von'),JSON.stringify({name:'sample',version:'workspace',artifact:'library',product:name,build:[{target:'x86_64-pc-windows-msvc'}]}));
  writeFileSync(join(dir,'source','main.v'),'namespace sample;\n'+source+'\n');
  const rc=Number(compiler.buildProject(dir,'node',out,JSON.stringify({buildHost:"x86_64-pc-windows-msvc",verbose:false})));
  const files=readdirSync(out,{recursive:true}).filter(f=>f.endsWith('.node'));
  if(expected===null) {assert.notEqual(rc,0); assert.equal(files.length,0);} else { assert.equal(rc,0); assert.equal(files.length,1); assert.equal(Number(req(join(out,files[0])).probe()),expected); }
  console.log(name,'passed');
 } catch(error) { failure=true; console.log(name,String(error)); }
}
process.exitCode=failure?1:0;
