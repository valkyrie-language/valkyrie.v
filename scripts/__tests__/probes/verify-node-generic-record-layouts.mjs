import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { cpSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { readArtifactEvidence } from '../../bootstrap-semantic-evidence.mjs';

const [addon, frozenInput, mode] = process.argv.slice(2);
const modes = ['default', 'provided', 'fallback', 'contract', 'wrong-argument'];
assert.ok(addon && frozenInput && modes.includes(mode),
    'Usage: node verify-node-generic-record-layouts.mjs <compiler addon> <frozen input> <' + modes.join('|') + '>');
const require = createRequire(import.meta.url);
const compiler = require(resolve(addon));
const target = 'x86_64-pc-windows-msvc';
const dir = mkdtempSync(fileURLToPath(new URL('../../../.cache/bootstrap/generic-record-', import.meta.url)));
console.log(dir, mode);
const input = join(dir, 'input'), app = join(input, 'probe'), out = join(dir, 'delivery');
cpSync(resolve(frozenInput), input, { recursive: true });
mkdirSync(join(app, 'source'), { recursive: true });
mkdirSync(out);
writeFileSync(join(app, 'legion.von'), JSON.stringify({
    name: 'sample', product: 'sample', artifact: 'library', host_abi: 'node-api', version: 'workspace',
    dependencies: { std: { version: 'workspace' } }, build: [{ target }],
}));

const defaultSource = `
[host_contract] structure Pair<T> { first:T, second:T }
private micro read_narrow(value:Pair<u32>, marker:i64)->i64 {
    if marker != 97 { return -201 }
    return (value.first as i64) + (value.second as i64)
}
private micro read_wide(value:Pair<i64>, marker:i64)->i64 {
    if marker != 93 { return -202 }
    return value.second
}
[export] micro probe(x:i64, y:i64)->i64 {
    let a:Pair<u32> = Pair { first:11_u32, second:31_u32 }
    let b:Pair<i64> = Pair { first:x, second:y }
    if read_narrow(a,97) != 42 { return -203 }
    if read_wide(b,93) != y { return -204 }
    if read_narrow(a,97) != 42 { return -205 }
    return y
}
`;
const hostTypes = `
[host_contract] structure Packet<T> { fallback:T }
[host_provider(sample::Packet)] private structure Alternative<U> { head:U, tail:◆U }
`;
const forbidden = `
[export] micro probe(x:i64, y:i64)->i64 {
    let p:Packet<i64> = Packet { fallback:x }
    return p.fallback
}
`;
const providedSource = `
[c("kernel32", "LocalAlloc")] private micro reserve(flags:u32, size:usize):◆u8
[c("kernel32", "LocalFree")] private micro release(base:◆u8):◆u8
structure Raw { first:i64, second:◆i64, guard:i64 }
private micro forward(p:Packet<i64>, dst:◆Packet<i64>, marker:i64)->i64 { dst.◆ = p; return marker }
[export] micro probe(x:i64,y:i64)->i64 {
    let a:◆u8 = reserve(64_u32,24_usize)
    if (a as usize) == 0 { return -201 }
    let b:◆u8 = reserve(64_u32,24_usize)
    if (b as usize) == 0 { release(a); return -202 }
    let src:◆Raw = a as ◆Raw
    let dst:◆Raw = b as ◆Raw
    let cell:◆i64 = b as ◆i64
    let address:usize = cell as usize
    src.◆ = Raw { first:y, second:cell, guard:7_i64 }
    dst.◆ = Raw { first:9_i64, second:a as ◆i64, guard:99_i64 }
    let read:◆Packet<i64> = a as ◆Packet<i64>
    let packet:Packet<i64> = read.◇
    let tail:i64 = forward(packet, b as ◆Packet<i64>, 93)
    let result:Raw = dst.◇
    let first:i64 = result.first
    let second:usize = result.second as usize
    let guard:i64 = result.guard
    let free_a:◆u8 = release(a)
    let free_b:◆u8 = release(b)
    if (free_a as usize) != 0 { return -203 }
    if (free_b as usize) != 0 { return -204 }
    if second != address { return -205 }
    if guard != 99 { return -206 }
    if tail != 93 { return -207 }
    return first
}
`;
const contractSource = `
[host_contract] structure Packet<T> { placeholder:T }
[host_provider(sample::Packet)] private structure Alternative<U> { first:U, second:U }
[host_contract] micro inspect<T>(value:Packet<T>, marker:i64)->T
[host_provider(sample::inspect)] private micro read_alternative<U>(value:Alternative<U>, marker:i64)->U {
    if marker == 93 { return value.second }
    return value.first
}
[c("kernel32", "LocalAlloc")] private micro reserve(flags:u32, size:usize):◆u8
[c("kernel32", "LocalFree")] private micro release(base:◆u8):◆u8
structure Wide { first:i64, second:i64 }
[export] micro probe(x:i64,y:i64)->i64 {
    let a:◆u8 = reserve(64_u32,16_usize)
    if (a as usize) == 0 { return -201 }
    let wide:◆Wide = a as ◆Wide
    wide.◆ = Wide { first:x, second:y }
    let packet_wide:◆Packet<i64> = a as ◆Packet<i64>
    let wide_value:i64 = inspect(packet_wide.◇,93)
    let packet_unsigned:◆Packet<u64> = a as ◆Packet<u64>
    let unsigned_value:u64 = inspect(packet_unsigned.◇,97)
    let released:◆u8 = release(a)
    if (released as usize) != 0 { return -202 }
    if unsigned_value != (x as u64) { return -203 }
    return wide_value
}
`;
const fixtures = {
    default: defaultSource,
    provided: hostTypes + providedSource,
    fallback: hostTypes + forbidden,
    contract: contractSource,
    'wrong-argument': contractSource.replace('value:Alternative<U>', 'value:Alternative<i64>'),
};
const source = 'namespace sample;\nusing std.primitive;\n' + fixtures[mode];
assert.equal(typeof fixtures[mode], 'string');
writeFileSync(join(app, 'source/main.v'), source);
const rc = compiler.buildProject(app, 'node', out, JSON.stringify({ buildHost: target, verbose: true }));
const receipt = readFileSync(join(out, target, 'backend-result.txt'), 'utf8');
const artifacts = readdirSync(out, { recursive: true }).filter(path => path.endsWith('.node'));
if (mode === 'fallback' || mode === 'wrong-argument') {
    assert.equal(rc, 1n, receipt);
    assert.deepEqual(artifacts, []);
    assert.match(receipt, mode === 'fallback' ? /diagnostic.code: valkyrie.target.unavailable_fallback_member/ :
        /diagnostic.code: valkyrie.typecheck.provider_signature/);
} else {
    assert.equal(rc, 0n, receipt);
    assert.equal(artifacts.length, 1);
    const evidence = readArtifactEvidence(receipt, target, 'node-api');
    if (mode === 'contract') {
        const represented = evidence.bindings.filter(([, value]) => value.startsWith('represented-body:'));
        assert.equal(represented.length, 2);
        assert.notEqual(represented[0][1], represented[1][1]);
    }
    const { probe } = require(join(out, artifacts[0]));
    for (const [x, y] of [[11n, 42n], [17n, -1n], [(1n << 63n) - 1n, -(1n << 63n)]]) {
        assert.equal(probe(x, y), y);
    }
}
console.log(mode, 'passed');
