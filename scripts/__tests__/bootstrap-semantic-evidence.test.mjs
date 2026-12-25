import assert from 'node:assert/strict';
import test from 'node:test';
import { readBootstrapSemanticEvidence } from '../bootstrap-semantic-evidence.mjs';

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
