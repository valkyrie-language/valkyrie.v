import assert from 'node:assert/strict';
import test from 'node:test';
import { join, resolve } from 'node:path';
import { readBootstrapSemanticEvidence, verifyBootstrapPackageGraph } from '../bootstrap-semantic-evidence.mjs';

const row = (kind, ...fields) => [kind, ...fields.map(field => Buffer.from(field).toString('hex'))].join('\t');
const surface = [row('export', 'execute', 'i64'), row('binding', 'clock', 'clock.native')];
const body = (identity, character) => row('function', identity, character.repeat(64));
const receipt = (...rows) => ['valkyrie.bootstrap-semantics/v0', ...rows].join('\n');

test('export-only receipts cannot establish convergence', () => {
    assert.throws(() => readBootstrapSemanticEvidence(receipt(...surface)), /Missing function body evidence/);
});

test('body changes remain visible with the same export and target surface', () => {
    const original = readBootstrapSemanticEvidence(receipt(...surface, body('execute-id', 'a'), body('callee-id', 'b')));
    const reordered = readBootstrapSemanticEvidence(receipt(body('callee-id', 'b'), ...surface, body('execute-id', 'a')));
    const changed = readBootstrapSemanticEvidence(receipt(...surface, body('execute-id', 'a'), body('callee-id', 'c')));
    assert.deepEqual(reordered, original);
    assert.deepEqual(changed.exports, original.exports);
    assert.deepEqual(changed.bindings, original.bindings);
    assert.notDeepEqual(changed.functions, original.functions);
});

test('duplicate or malformed function evidence is rejected', () => {
    assert.throws(() => readBootstrapSemanticEvidence(receipt(...surface, body('callee-id', 'a'), body('callee-id', 'b'))), /duplicate function body/);
    assert.throws(() => readBootstrapSemanticEvidence(receipt(...surface, row('function', 'callee-id', 'short'))), /function body/);
});

test('package graph accepts only sources present in the frozen package closure', () => {
    const root = resolve('snapshot');
    const project = join(root, 'projects', 'app');
    const library = join(root, 'projects', 'lib');
    const appHash = '0'.repeat(64);
    const libHash = '1'.repeat(64);
    const sourceHash = '2'.repeat(64);
    const app = project + '|app@workspace#' + appHash;
    const lib = library + '|lib@workspace#' + libHash;
    const request = [
        'demand: exports', 'include_test_sources: false', 'root_package_id: ' + app, 'package_count: 2',
        'package_id: ' + app, 'package_name: app', 'package_dir: ' + project,
        'package_dependency.lib: ' + lib, 'package_file_count: 1', 'source: ' + sourceHash + ' source/main.v',
        'package_id: ' + lib, 'package_name: lib', 'package_dir: ' + library,
        'package_file_count: 1', 'source: ' + sourceHash + ' script/case/source/code.ggs', 'file_count: 2',
    ].join('\n');
    const frozen = new Map([
        ['projects/app/legion.von', appHash], ['projects/app/source/main.v', sourceHash],
        ['projects/lib/legion.von', libHash], ['projects/lib/script/case/source/code.ggs', sourceHash],
        ['projects/lib/test/ignored.test.v', sourceHash], ['projects/unrelated/source/other.v', sourceHash],
    ]);
    const verify = (text = request, input = frozen) => verifyBootstrapPackageGraph(text, root, project, input);
    assert.equal(verify().length, 2);
    assert.throws(() => verify(request.replace(sourceHash + ' source/main.v', libHash + ' source/main.v')), /differs from frozen input/);
    assert.throws(() => verify(request.replace('package_dependency.lib: ' + lib, 'package_dependency.lib: missing')), /Unbound package dependency/);
    assert.throws(() => verify(request, new Map([...frozen, ['projects/lib/source/omitted.v', sourceHash]])), /Omitted frozen source/);
    assert.throws(() => verify(request.replace('script/case/source/code.ggs', 'source/../script/case/source/code.ggs')), /Invalid package source path/);
    assert.throws(() => verify(request.replaceAll(appHash, libHash)), /manifest is not the frozen input/);
});
