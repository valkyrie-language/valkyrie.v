import assert from 'node:assert/strict';
import test from 'node:test';
import {join} from 'node:path';
import {createHash} from 'node:crypto';
import {mkdirSync, mkdtempSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import { readArtifactEvidence, readBootstrapSemanticEvidence, verifyBootstrapPackageGraph } from '../bootstrap-semantic-evidence.mjs';

const row = (kind, ...fields) => [kind, ...fields.map(field => Buffer.from(field).toString('hex'))].join('\t');
const entry = '1'.repeat(64), callee = '2'.repeat(64), contract = '3'.repeat(64);
const surface = [row('export', 'execute', entry, 'signed-bigint'), row('binding', 'target', 'win64'),
    row('binding', 'host', 'node-api'), row('binding', 'library', 'node.exe'), row('binding', entry, 'body:' + entry)];
const redirect = row('binding', contract, 'body:' + callee);
const body = (identity, character, ...calls) => row('function', identity, character.repeat(64), ...calls);
const receipt = (...rows) => ['valkyrie.bootstrap-semantics/v0', ...rows].join('\n');

test('export-only receipts cannot establish convergence', () => {
    assert.throws(() => readBootstrapSemanticEvidence(receipt(...surface)), /Missing function body evidence/);
});

test('body changes remain visible with the same export and target surface', () => {
    const original = readBootstrapSemanticEvidence(receipt(...surface, redirect, body(entry, 'a', contract), body(callee, 'b')));
    const reordered = readBootstrapSemanticEvidence(receipt(body(callee, 'b'), ...surface, redirect, body(entry, 'a', contract)));
    const changed = readBootstrapSemanticEvidence(receipt(...surface, redirect, body(entry, 'a', contract), body(callee, 'c')));
    assert.deepEqual(reordered, original);
    assert.deepEqual(changed.exports, original.exports);
    assert.deepEqual(changed.bindings, original.bindings);
    assert.notDeepEqual(changed.functions, original.functions);
});

test('duplicate or malformed function evidence is rejected', () => {
    assert.throws(() => readBootstrapSemanticEvidence(receipt(...surface, body(callee, 'a'), body(callee, 'b'))), /duplicate function body/);
    assert.throws(() => readBootstrapSemanticEvidence(receipt(...surface, row('function', callee, 'short'))), /function body/);
});

test('represented calls require reachable bodies and contribute their layout to convergence', () => {
    const root = body(entry, 'a', contract);
    const leaf = body(callee, 'b');
    const adapted = digest => row('binding', contract, 'represented-body:' + callee + ':' + digest);
    const check = (...rows) => readBootstrapSemanticEvidence(receipt(...surface, ...rows));
    assert.throws(() => check(root, adapted('c'.repeat(64))), /No body/);
    assert.throws(() => check(root, adapted('short'), leaf), /Invalid projected binding/);
    assert.throws(() => check(body(entry, 'a'), adapted('c'.repeat(64))), /Unused binding/);
    assert.notDeepEqual(check(root, adapted('c'.repeat(64)), leaf).bindings,
        check(root, adapted('d'.repeat(64)), leaf).bindings);
});

test('only the projected closure can satisfy a receipt', () => {
    const root = body(entry, 'a', contract);
    const leaf = body(callee, 'b');
    const check = (...rows) => readBootstrapSemanticEvidence(receipt(...surface, ...rows));
    const forwarded = (...rows) => readBootstrapSemanticEvidence(receipt(...surface.slice(0, -1), ...rows));
    assert.throws(() => forwarded(leaf), /Missing export body binding/);
    assert.doesNotThrow(() => forwarded(row('binding', entry, 'body:' + callee), leaf));
    assert.throws(() => check(root, redirect), /No body/);
    assert.throws(() => check(root, leaf), /Missing binding/);
    assert.throws(() => check(body(entry, 'a'), leaf), /Unreachable body/);
    assert.throws(() => check(body(entry, 'a'), redirect), /Unused binding/);
    assert.doesNotThrow(() => check(root, redirect, body(callee, 'b', contract)));
    assert.doesNotThrow(() => check(root, row('binding', contract, 'import:' + callee + ':' + 'c'.repeat(64))));
});

test('artifact metadata binds exactly one receipt to its target and host', () => {
    const hex = value => Buffer.from(value).toString('hex');
    const value = receipt(...surface, body(entry, 'a'));
    const line = 'artifact_metadata: ' + hex('valkyrie.bootstrap-semantics/v0') + ' ' + hex(value);
    const read = text => readArtifactEvidence(text, 'win64', 'node-api');
    assert.deepEqual(read(line), readBootstrapSemanticEvidence(value));
    assert.throws(() => read('success: true'), /one semantic receipt/);
    assert.throws(() => read(line + '\n' + line), /one semantic receipt/);
    assert.throws(() => readArtifactEvidence(line, 'another', 'node-api'), /Wrong projection/);
    assert.throws(() => readArtifactEvidence(line, 'win64', 'another'), /Wrong host/);
});

test('package graph accepts only sources present in the frozen package closure', () => {
    const root = mkdtempSync(join(tmpdir(), 'bootstrap-graph-'));
    const project = join(root, 'projects', 'app');
    const library = join(root, 'projects', 'lib');
    function manifest(dir, text) {
        mkdirSync(dir, {recursive: true});
        writeFileSync(join(dir, 'legion.von'), text);
        return createHash('sha256').update(text).digest('hex');
    }
    const appHash = manifest(project, '{name:"app",version:"workspace",dependencies:{lib:"workspace",other:{package:"lib",version:"workspace"},},}');
    const libHash = manifest(library, '{name:"lib",version:"workspace"}');
    const sourceHash = '2'.repeat(64);
    const app = project + '|app@workspace#' + appHash;
    const lib = library + '|lib@workspace#' + libHash;
    const request = [
        'canonical_target: x86_64-pc-windows-msvc', 'demand: exports', 'include_test_sources: false', 'root_package_id: ' + app, 'package_count: 2',
        'package_id: ' + app, 'package_name: app', 'package_dir: ' + project,
        'package_dependency.lib: ' + lib, 'package_dependency.other: ' + lib, 'package_file_count: 1', 'source: ' + sourceHash + ' source/main.v',
        'package_id: ' + lib, 'package_name: lib', 'package_dir: ' + library,
        'package_file_count: 1', 'source: ' + sourceHash + ' script/case/source/code.ggs', 'file_count: 2',
    ].join('\n');
    const frozen = new Map([
        ['projects/app/legion.von', appHash], ['projects/app/source/main.v', sourceHash],
        ['projects/lib/legion.von', libHash], ['projects/lib/script/case/source/code.ggs', sourceHash],
        ['projects/lib/test/ignored.test.v', sourceHash], ['projects/unrelated/source/other.v', sourceHash],
    ]);
    const members = new Map([['app', 'projects/app'], ['lib', 'projects/lib']]);
    const verify = (text = request, input = frozen) => verifyBootstrapPackageGraph(text, root, project, input, members);
    assert.equal(verify().length, 2);
    const replacement = join(root, 'other', 'lib');
    const replacementHash = manifest(replacement, '{name:"lib",version:"workspace"}');
    const substituted = new Map([...frozen, ['other/lib/legion.von', replacementHash],
        ['other/lib/script/case/source/code.ggs', sourceHash]]);
    assert.throws(() => verify(request.replaceAll(library, replacement), substituted), /Unexpected workspace package: lib/);
    assert.throws(() => verify(request.replace('package_dependency.other: ' + lib, '')), /Wrong direct dependencies/);
    assert.throws(() => verify(request.replace('package_dependency.lib:', 'package_dependency.renamed:')), /Wrong direct dependencies/);
    const inputs = new Map([...frozen, ['projects/lib/source/leaf.s', sourceHash]]);
    assert.throws(() => verify(request, inputs), /Omitted frozen source/);
    const withLeaf = request.replace('package_file_count: 1\nsource: ' + sourceHash + ' script/',
        'package_file_count: 2\nsource: ' + sourceHash + ' source/leaf.s\nsource: ' + sourceHash + ' script/').replace('\nfile_count: 2', '\nfile_count: 3');
    assert.equal(verify(withLeaf, inputs).length, 2);
    assert.throws(() => verify(withLeaf.replace(sourceHash + ' source/leaf.s', libHash + ' source/leaf.s'), inputs), /differs from frozen input/);
    assert.throws(() => verify(request.replace(sourceHash + ' source/main.v', libHash + ' source/main.v')), /differs from frozen input/);
    assert.throws(() => verify(request.replace('package_dependency.lib: ' + lib, 'package_dependency.lib: missing')), /Unbound package dependency/);
    assert.throws(() => verify(request, new Map([...frozen, ['projects/lib/source/omitted.v', sourceHash]])), /Omitted frozen source/);
    assert.throws(() => verify(request.replace('script/case/source/code.ggs', 'source/../script/case/source/code.ggs')), /Invalid package source path/);
    assert.throws(() => verify(request.replaceAll(appHash, libHash)), /manifest is not the frozen input/);
});
