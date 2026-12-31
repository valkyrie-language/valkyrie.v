import assert from 'node:assert/strict';
import {cpSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

const [addon, frozenInput] = process.argv.slice(2);
assert.ok(addon && frozenInput, 'Usage: node verify-node-unit-calls.mjs <compiler addon> <frozen input>');
const require = createRequire(import.meta.url);
const compiler = require(resolve(addon));
const target = 'x86_64-pc-windows-msvc';
const cache = fileURLToPath(new URL('../../../.cache/bootstrap/', import.meta.url));
const root = mkdtempSync(join(cache, 'node-unit-'));
console.log(root);
const input = join(root, 'input');
const app = join(input, 'probe');
const output = join(root, 'delivery');
cpSync(resolve(frozenInput), input, {recursive: true});
mkdirSync(join(app, 'source'), {recursive: true});
mkdirSync(output);
writeFileSync(join(app, 'legion.von'), JSON.stringify({
    name: 'sample', product: 'sample', artifact: 'library', host_abi: 'node-api', version: 'workspace',
    dependencies: {std: {version: 'workspace'}},
    build: [{target}],
}));
writeFileSync(join(app, 'source/main.v'), `namespace sample;
using std.primitive;

[c("kernel32", "LocalAlloc")] private micro allocate(flags: u32, bytes: usize): ◆u8
[c("kernel32", "LocalFree")] private micro release(block: ◆u8): ◆u8

micro write_direct(slot: ◆i64, value: i64) -> unit {
    slot.◆ = value
    return ()
}

micro write_indirect(slot: ◆i64, value: i64) -> unit {
    slot.◆ = value
    return
}

micro invoke(action: micro(◆i64, i64) -> unit, slot: ◆i64, token: unit, value: i64) -> unit {
    action(slot, value)
}

micro release_and_record(block: ◆u8, status: ◆usize) -> unit {
    status.◆ = release(block) as usize
}

[export] micro probe(value: i64) -> i64 {
    let block: ◆u8 = allocate(64_u32, 8_usize)
    if (block as usize) == 0 { return -2 }
    let status: ◆u8 = allocate(64_u32, 8_usize)
    if (status as usize) == 0 {
        release(block)
        return -4
    }
    let release_status: ◆usize = status as ◆usize
    release_status.◆ = 1_usize
    let slot: ◆i64 = block as ◆i64
    let token: unit = write_direct(slot, value)
    let written: i64 = slot.◇
    invoke(write_indirect, slot, token, 73_i64)
    let sentinel: i64 = slot.◇
    release_and_record(block, release_status)
    let retained: usize = release_status.◇
    let released_status: ◆u8 = release(status)
    if retained != 0 { return -5 }
    if (released_status as usize) != 0 { return -6 }
    if sentinel != 73 { return -3 }
    return written
}
`);
const status = compiler.buildProject(app, 'node', output, JSON.stringify({buildHost: target, verbose: true}));
const result = readFileSync(join(output, target, 'backend-result.txt'), 'utf8');
assert.equal(status, 0n, result);
const artifacts = readdirSync(output, {recursive: true}).filter(path => path.endsWith('.node'));
assert.equal(artifacts.length, 1);
const {probe} = require(join(output, artifacts[0]));
for (const value of [0n, 1n, -31n, 0x1234567890ABCDEFn, -(1n << 63n), (1n << 63n) - 1n]) {
    assert.equal(probe(value), value);
}
console.log('six Win64 executions passed direct and indirect unit calls, unit argument and release');
