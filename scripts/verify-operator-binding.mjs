import assert from 'node:assert/strict';
import {mkdirSync, mkdtempSync, readFileSync, readdirSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {join, resolve} from 'node:path';

const require = createRequire(import.meta.url);
assert.ok(process.argv[2], 'Usage: node verify-operator-binding.mjs <compiler addon>');
const compiler = require(resolve(process.argv[2]));
const host = 'x86_64-pc-windows-msvc';
const root = mkdtempSync(join(tmpdir(), 'operator-binding-'));
console.log(root);
const manifest = {version: 'workspace', build: [{target: host}]};
function project(dir, name, settings, source) {
    mkdirSync(join(dir, 'source'), {recursive: true});
    writeFileSync(join(dir, 'legion.von'), JSON.stringify({...manifest, name, ...settings}));
    writeFileSync(join(dir, 'source/main.v'), 'namespace ' + name + ';\n' + source + '\n');
}
function compile(label, source, rejected = false, dependency = '') {
    const dir = join(root, label);
    const app = join(dir, 'app');
    const out = join(dir, 'out');
    const dependencies = dependency ? {math: {version: 'workspace'}} : {};
    project(app, 'sample', {product: 'demo', artifact: 'library', dependencies}, source);
    if (dependency) {
        project(join(dir, 'math'), 'math', {}, dependency);
        writeFileSync(join(dir, 'legions.von'), JSON.stringify({members: ['app', 'math']}));
    }
    mkdirSync(out);
    const rc = compiler.buildProject(app, 'node', out, JSON.stringify({buildHost: host, verbose: false}));
    const files = readdirSync(out, {recursive: true}).filter(f => f.endsWith('.node'));
    const receipt = readFileSync(join(out, host, 'backend-result.txt'), 'utf8');
    assert.equal(rc, rejected ? 1n : 0n, label + '\n' + receipt);
    assert.equal(files.length, rejected ? 0 : 1, label);
    if (rejected) {
        assert.match(receipt, /^diagnostic.stage: typecheck\s*$/m);
        assert.match(receipt, /^diagnostic.owner: nyar\.language\.valkyrie\s*$/m);
        return;
    }
    const file = join(out, files[0]);
    const api = require(file);
    assert.deepEqual(Object.keys(api), ['pickNumber']);
    assert.equal(api.pickNumber(11n, 42n), 42n);
    assert.equal(api.pickNumber(42n, -9n), -9n);
    return readFileSync(file);
}
const entry = expr => '[export]\nmicro pick_number(a: i64, b: i64) -> i64 { return ' + expr + ' }';
const declaration = 'imply i64 { infix `++`(self, rhs: i64): i64 { return rhs } }\n';
const infix = compile('infix', declaration + entry('a ++ b'));
const explicit = compile('explicit', declaration + entry('a.`++`(b)'));
assert.ok(infix.equals(explicit), 'operator and explicit call must emit identical bytes');
const unary = 'imply i64 { prefix `-`(self): Self { return self } }\n';
const prefix = compile('prefix', unary + entry('-b'));
assert.ok(prefix.equals(compile('explicit-prefix', unary + entry('b.`-`()'))));
compile('prefix-as-infix', unary + entry('a.`-`(b)'), true);
compile('ordinary-explicit', declaration.replace('infix', 'micro') + entry('a.`++`(b)'), true);
const contract = '[host_contract] micro read(item: i64): i64\n';
const first = '[host_provider(sample::read)] private micro first(item: i64): i64 { return item }\n';
const both = first + first.replace('first', 'second');
compile('provider-missing', contract + entry('read(b)'), true);
compile('provider-selected', contract + first + entry('read(b)'));
compile('provider-conflict', contract + both + entry('read(b)'), true);
compile('provider-unused', contract + both + entry('b'));
compile('provider-wrong-argument', contract + first.replace('item: i64', 'item: utf8').replace('return item', 'return 0') + entry('read(b)'), true);
compile('provider-wrong-result', contract + first.replace(': i64 { return item', ': bool { return true') + entry('read(b)'), true);
compile('prefix-word', unary.replace('`-`', '`not`') + entry('not b'));
compile('no-prefix-alias', unary.replace('`-`', '`!`') + entry('not b'), true);
compile('explicit-word', unary.replace('`-`', '`not`') + entry('b.`not`()'));
compile('wrong-unary-form', unary.replace('`-`', '`++`') + entry('b.`++`()'), true);
const free = 'micro `++`(x:i64, y:i64):i64 { return y }\n';
compile('free-operator', free + entry('`++`(a,b)'), true);
compile('qualified-operator', free + entry('sample::`++`(a,b)'), true);
compile('provider-by-reference', contract + first.replace('item: i64', 'item: &i64').replace('return item', 'return 0') + entry('read(b)'), true);
compile('custom-add', declaration.replace('++', '+') + entry('a + b'));
compile('distinct-times', declaration.replace('++', '×') + entry('a × b'));
compile('no-times-alias', declaration.replace('++', '*') + entry('a × b'), true);
compile('unimplemented', 'micro absent(x: i64) -> i64\n' + entry('absent(b)'), true);
compile('unimplemented-op', 'imply i64 { infix `++`(self, rhs: i64): i64 }\n' + entry('a ++ b'), true);
const protocol = 'trait Choose { infix `++`(self, rhs: Self): Self { return rhs } }\n';
compile('trait-default', protocol + 'imply i64: Choose { }\n' + entry('a ++ b'));
compile('trait-override', protocol.replace('return rhs', 'return self') +
    declaration.replace('imply i64', 'imply i64: Choose') + entry('a ++ b'));
compile('abstract-only', protocol.replace(' { return rhs }', '') + 'imply i64: Choose { }\n' + entry('a ++ b'), true);
compile('missing', entry('a ++ b'), true);
compile('wrong-fixity', declaration.replace('infix', 'micro') + entry('a ++ b'), true);
compile('wrong-argument', declaration.replace('rhs: i64', 'rhs: utf8').replace('return rhs', 'return self') + entry('a ++ b'), true);
compile('two-packages', 'using math.{adjust};\n' + entry('adjust(b)'), false,
    '[export]\nmicro adjust(value: i64) -> i64 { return value }');
const invalidBody = 'micro broken(value: i64) -> i64 { return value ++ value }\n';
compile('unused-body', invalidBody + entry('b'));
compile('called-body', invalidBody + entry('broken(b)'), true);
compile('operator-body', declaration.replace('return rhs', 'return missing(rhs)') + entry('a ++ b'), true);
compile('unused-dependency-export', 'using math.{adjust};\n' + entry('adjust(b)'), false,
    '[export]\n' + invalidBody + 'micro adjust(value: i64) -> i64 { return value }');
compile('called-dependency', 'using math.{broken};\n' + entry('broken(b)'), true, invalidBody);
compile('generic-body', 'micro pick<T>(value: T) -> T { return value }\n' + entry('pick(b)'));
compile('bad-instance', 'micro pick<T>(value: T) -> T { return value ++ value }\n' + entry('pick(b)'), true);
console.log('Operator binding, byte identity, typecheck rejection and dependency exports passed.');
