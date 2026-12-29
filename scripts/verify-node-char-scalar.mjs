import assert from 'node:assert/strict';
import {mkdirSync, mkdtempSync, readdirSync, readFileSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {join, resolve} from 'node:path';

const [addonPath] = process.argv.slice(2);
assert.ok(addonPath, 'Usage: node verify-node-char-scalar.mjs <legion.node>');
const require = createRequire(import.meta.url);
const compiler = require(resolve(addonPath));
const root = mkdtempSync(join(tmpdir(), 'legion-char-scalar-'));
console.log('Fixture and outputs:', root);
const project = join(root, 'sample');
const source = join(project, 'source', 'main.v');
const target = 'x86_64-pc-windows-msvc';
mkdirSync(join(project, 'source'), {recursive: true});
writeFileSync(join(root, 'legions.von'), JSON.stringify({members: ['sample']}));
writeFileSync(join(project, 'legion.von'), JSON.stringify({
    name: 'sample', version: 'workspace', product: 'scalar', artifact: 'library',
    dependencies: {}, build: [{target}],
}));

function program(pattern) {
    return `namespace sample;
type Letter = char
micro pick(x: Letter) -> i64 {
    match x {
        case '${pattern}': return 1
        else: return 0
    }
}
[export]
micro probe() -> i64 { return pick('𐐷') * 2 + pick('𐐸') }
`;
}

const output = join(root, 'valid');
writeFileSync(source, program('𐐷'));
assert.equal(Number(compiler.buildProject(project, 'node', output, JSON.stringify({buildHost:"x86_64-pc-windows-msvc",verbose:false}))), 0);
const files = readdirSync(output, {recursive: true}).filter(path => path.endsWith('.node'));
assert.equal(files.length, 1);
assert.equal(require(join(output, files[0])).probe(), 2n);

const invalid = join(root, 'invalid');
writeFileSync(source, program('𐐷a'));
assert.equal(Number(compiler.buildProject(project, 'node', invalid, JSON.stringify({buildHost:"x86_64-pc-windows-msvc",verbose:false}))), 1);
const result = readFileSync(join(invalid, target, 'backend-result.txt'), 'utf8');
assert.ok(result.split('\n').some(line => line.trimEnd() === 'diagnostic.stage: typecheck'));
assert.ok(!readdirSync(invalid, {recursive: true}).some(path => path.endsWith('.node')));
