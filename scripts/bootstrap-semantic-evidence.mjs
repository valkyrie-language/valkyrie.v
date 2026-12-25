import assert from 'node:assert/strict';

// Function identities are canonical declaration and instance keys. The digest
// describes the actual canonical MIR body; neither field is a display name.
export function readBootstrapSemanticEvidence(text) {
    const [version, ...rows] = text.trimEnd().split(/\r?\n/);
    assert.equal(version, 'valkyrie.bootstrap-semantics/v0');
    const exports = new Map();
    const bindings = new Map();
    const functions = new Map();
    for (const row of rows) {
        const [tag, ...fields] = row.split('\t');
        assert.ok(fields.every(field => /^(?:[0-9a-f]{2})+$/.test(field)), 'Invalid semantic evidence field');
        const decoded = fields.map(field => new TextDecoder('utf-8', { fatal: true }).decode(Buffer.from(field, 'hex')));
        const identity = decoded[0];
        if (tag === 'export') {
            assert.ok(decoded.length >= 2 && !exports.has(identity), 'Invalid or duplicate export evidence');
            exports.set(identity, decoded.slice(1));
        } else if (tag === 'binding') {
            assert.ok(decoded.length === 2 && !bindings.has(identity), 'Invalid or duplicate target binding evidence');
            bindings.set(identity, decoded[1]);
        } else if (tag === 'function') {
            assert.ok(decoded.length === 2 && /^[0-9a-f]{64}$/.test(decoded[1]) && !functions.has(identity),
                'Invalid or duplicate function body evidence');
            functions.set(identity, decoded[1]);
        } else {
            assert.fail('Unknown semantic evidence tag: ' + tag);
        }
    }
    assert.ok(exports.size > 0 && bindings.size > 0, 'Missing export or target binding evidence');
    assert.ok(functions.size > 0, 'Missing function body evidence');
    const ordered = entries => Array.from(entries).sort(([left], [right]) => left < right ? -1 : left > right ? 1 : 0);
    return { exports: ordered(exports), bindings: ordered(bindings), functions: ordered(functions) };
}
