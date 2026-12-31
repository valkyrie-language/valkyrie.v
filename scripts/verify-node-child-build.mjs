import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {basename, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {writeNodeArithmeticFixture} from './bootstrap-lib.mjs';
import {readCheckedG1, snapshotManifest} from './g0-check/workspace.mjs';
import {verifyBootstrapPackageGraph} from './bootstrap-semantic-evidence.mjs';

const [directory, expectedReceipt, cliPath] = process.argv.slice(2);
assert.ok(directory && expectedReceipt && process.argv.length <= 5,
    'Usage: node verify-node-child-build.mjs <chain> <G1 receipt hash> [legion.mjs]');
const chain = resolve(directory);
const {receipt, compiler, predecessor, files, members} = readCheckedG1(chain, expectedReceipt);
const cache = fileURLToPath(new URL('../.cache/bootstrap/', import.meta.url));
mkdirSync(cache, {recursive: true});
const root = mkdtempSync(join(cache, 'legion-child-build-'));
console.log('Fixture and outputs:', root);
const input = join(root, 'input');
cpSync(join(chain, 'input'), input, {recursive: true, filter: path => basename(path) !== '.cache'});
assert.deepEqual(snapshotManifest(input), files);
members.set('sample', 'fixture/app');
members.set('math', 'fixture/lib');
const fullTarget = receipt.target;
const filename = 'child.win32-x64-msvc.node';
const {app, main: mainPath, math: mathPath, mainSource, dependencySource} = writeNodeArithmeticFixture(join(input, 'fixture'), fullTarget);
const artifact = out => join(out, fullTarget, filename);
const resultPath = out => join(out, fullTarget, 'backend-result.txt');
const setDependency = expr => writeFileSync(mathPath, dependencySource(expr));
const hash = file => createHash('sha256').update(readFileSync(file)).digest('hex');
const require = createRequire(import.meta.url);
const addon = require(compiler);

function fixtureManifest() {
    return snapshotManifest(input);
}

function verifyRequest(out, before) {
    const request = readFileSync(join(out, fullTarget, 'backend-request.txt'), 'utf8');
    verifyBootstrapPackageGraph(request, input, app, new Map(before), members);
}

const one = join(root, 'one');
const two = join(root, 'two');
const cliOut = join(root, 'cli');
function buildApi(out) {
    const before = fixtureManifest();
    const result = addon.buildProject(app, 'node', out, JSON.stringify({buildHost:fullTarget,verbose:false}));
    if (result === 0n) verifyRequest(out, before);
    assert.deepEqual(fixtureManifest(), before, 'Fixture input changed during build');
    return result;
}
function runNode(program, ...args) {
    const result = spawnSync(process.execPath, ['-e', program, ...args], {encoding: 'utf8'});
    assert.equal(result.status, 0, result.stderr);
}
function buildCli() {
    return spawnSync(process.execPath, [resolve(cliPath), 'build', app, '--target', 'node', '--output', cliOut], {encoding: 'utf8'});
}
function check(order) {
    const [a, b] = order;
    runNode(
        'const assert = require("node:assert/strict");' +
        'const a=require(process.argv[1]), b=require(process.argv[3]);' +
        'for(let i=0;i<20;i++) for(const [m, delta] of [[a,BigInt(process.argv[2])],[b,BigInt(process.argv[4])]]) {' +
        'assert.deepEqual(Object.keys(m),["pickNumber"]); assert.equal(m.pickNumber.name,"pickNumber");' +
        'assert.equal(m.pickNumber(7n),7n+delta); assert.equal(m.pickNumber(10n),10n+delta);}',
        a[0], a[1], b[0], b[1],
    );
}

setDependency('value + 35');
assert.equal(buildApi(one), 0n, 'buildProject loaded but did not compile the two-package project');
const oldHash = hash(artifact(one));
setDependency('value + 24');
assert.equal(buildApi(two), 0n);
assert.notEqual(hash(artifact(two)), oldHash);
check([[artifact(one), '35'], [artifact(two), '24']]);
check([[artifact(two), '24'], [artifact(one), '35']]);

// A 线隔离反例：同 namespace 跨文件调用必须显式导入且导入目标必须匹配。
const validMain = readFileSync(mainPath, 'utf8');
writeFileSync(mainPath, mainSource(''));
rmSync(resultPath(one), {force: true});
assert.equal(buildApi(one), 1n, 'missing import must reject cross file call');
assert.equal(hash(artifact(one)), oldHash, 'failed visibility check must keep previous artifact');
writeFileSync(mainPath, mainSource('using math.{other};'));
rmSync(resultPath(one), {force: true});
assert.equal(buildApi(one), 1n, 'unrelated import must reject cross file call');
assert.equal(hash(artifact(one)), oldHash, 'failed wrong import must keep previous artifact');
writeFileSync(mainPath, validMain);

let cliHash;
if (cliPath) {
    const run = buildCli();
    assert.equal(run.status, 0, run.stderr);
    check([[artifact(cliOut), '24'], [artifact(one), '35']]);
    cliHash = hash(artifact(cliOut));
}

function readCompileFailure(out, dependencyHash) {
    const lines = readFileSync(resultPath(out), 'utf8').split(/\r?\n/);
    function field(name) {
        const prefix = name + ': ';
        const matches = lines.filter(line => line.startsWith(prefix));
        assert.equal(matches.length, 1, 'Expected one result field ' + name);
        return matches[0].slice(prefix.length);
    }
    assert.equal(field('success'), 'false');
    assert.equal(field('diagnostic.stage'), 'parse');
    assert.equal(field('diagnostic.relative_path'), 'source/adjust.v');
    assert.equal(field('diagnostic.source_sha256'), dependencyHash);
    const owner = field('diagnostic.owner');
    const code = field('diagnostic.code');
    const packageId = field('diagnostic.package_id');
    const line = Number(field('diagnostic.line'));
    const column = Number(field('diagnostic.column'));
    assert.ok(owner && code && packageId, 'Compiler diagnostic must identify its owner, code and dependency');
    assert.equal(line, 3, 'Expected the error on the dependency function');
    assert.ok(Number.isSafeInteger(column) && column > 1, 'Expected the error within the dependency function');
    return {owner, code, packageId, line, column};
}

setDependency('value +');
const brokenHash = hash(mathPath);
rmSync(resultPath(one), {force: true});
assert.equal(buildApi(one), 1n);
const apiDiagnostic = readCompileFailure(one, brokenHash);
assert.equal(hash(artifact(one)), oldHash);
if (cliPath) {
    rmSync(resultPath(cliOut), {force: true});
    const failed = buildCli();
    assert.equal(failed.status, 1, 'Expected the CLI to report a compile failure: ' + failed.stderr);
    assert.deepEqual(readCompileFailure(cliOut, brokenHash), apiDiagnostic);
    assert.equal(hash(artifact(cliOut)), cliHash);
}
assert.equal(hash(compiler), predecessor.artifactDigest);
console.log('Two fixture revisions built, checked in both load orders, and retained on compile failure.');
