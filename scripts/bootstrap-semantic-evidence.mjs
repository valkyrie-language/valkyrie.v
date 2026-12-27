import assert from 'node:assert/strict';
import {isAbsolute, relative, sep} from 'node:path';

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

// Verify the producer's request against the already frozen source bytes. The
// normalized graph is meaningful only after each stage passed this check.
export function verifyBootstrapPackageGraph(request, snapshotRoot, expectedRoot, frozenFiles) {
    const lines = request.split(/\r?\n/);
    const field = (name, rows = lines) => {
        const prefix = name + ': ';
        const matches = rows.filter(row => row.startsWith(prefix));
        assert.equal(matches.length, 1, 'Expected one request field: ' + name);
        return matches[0].slice(prefix.length);
    };
    const count = (name, rows) => {
        const value = field(name, rows);
        assert.match(value, /^(?:0|[1-9]\d*)$/u, 'Invalid count: ' + name);
        const number = Number(value);
        assert.ok(Number.isSafeInteger(number), 'Count exceeds safe range: ' + name);
        return number;
    };
    const rel = file => {
        assert.ok(isAbsolute(file), 'Expected an absolute package path: ' + file);
        const path = relative(snapshotRoot, file).split(sep).join('/');
        assert.ok(path && !isAbsolute(path) && !path.split('/').includes('..'), 'Package leaves frozen input: ' + file);
        return path;
    };
    assert.equal(field('demand'), 'exports');
    assert.equal(field('include_test_sources'), 'false');
    const packages = new Map();
    const directories = new Set();
    const byPackage = new Map();
    for (let i = 0; i < lines.length; i++) {
        if (!lines[i].startsWith('package_id: ')) continue;
        const start = i;
        while (i + 1 < lines.length && !/^(?:package_id: |file_count: )/.test(lines[i + 1])) i++;
        const rows = lines.slice(start, i + 1);
        const id = field('package_id', rows);
        const parts = /^([^|]+)\|([^@#|]+)@([^#|]*)#([0-9a-f]{64})$/u.exec(id);
        assert.ok(parts && !packages.has(id), 'Invalid or duplicate package identity');
        const [, directory, name, version, digest] = parts;
        const path = rel(directory);
        assert.ok(!directories.has(path), 'Duplicate package directory: ' + path);
        directories.add(path);
        assert.equal(rel(field('package_dir', rows)), path);
        assert.equal(field('package_name', rows), name);
        assert.equal(frozenFiles.get(path + '/legion.von'), digest, 'Package manifest is not the frozen input: ' + path);
        const pkg = { identity: [path, name, version, digest], edges: new Map(), sources: new Map() };
        packages.set(id, pkg);
        byPackage.set(path, pkg);
        for (const row of rows) {
            if (row.startsWith('package_dependency.')) {
                const edge = /^package_dependency\.([^:]+): (.+)$/u.exec(row);
                assert.ok(edge && !pkg.edges.has(edge[1]), 'Invalid or duplicate dependency edge: ' + row);
                pkg.edges.set(edge[1], edge[2]);
            } else if (row.startsWith('source: ')) {
                const source = /^source: ([0-9a-f]{64}) (.+)$/u.exec(row);
                assert.ok(source, 'Malformed source receipt: ' + row);
                const [, sourceDigest, file] = source;
                assert.ok(/^(?:source|script)\/.+\.(?:v|ggs)$/iu.test(file) && !file.includes('\\')
                    && file.split('/').every(part => part && part !== '..' && part !== '.'), 'Invalid package source path: ' + file);
                assert.ok(!pkg.sources.has(file), 'Duplicate package source: ' + file);
                assert.equal(frozenFiles.get(path + '/' + file), sourceDigest, 'Source differs from frozen input: ' + path + '/' + file);
                pkg.sources.set(file, sourceDigest);
            }
        }
        assert.equal(pkg.sources.size, count('package_file_count', rows), 'Package source count differs: ' + path);
    }
    assert.ok(packages.size > 1, 'Missing package closure');
    assert.equal(packages.size, count('package_count'));
    const root = field('root_package_id');
    assert.equal(packages.get(root)?.identity[0], rel(expectedRoot), 'Receipt does not describe the expected root');
    const reached = new Set();
    const pending = [root];
    while (pending.length) {
        const id = pending.pop();
        if (reached.has(id)) continue;
        reached.add(id);
        const pkg = packages.get(id);
        assert.ok(pkg, 'Unbound package dependency: ' + id);
        for (const to of pkg.edges.values()) pending.push(to);
    }
    assert.equal(reached.size, packages.size, 'Unreachable package in build receipt');
    for (const [path, pkg] of byPackage) {
        for (const [file] of frozenFiles) {
            if (!file.startsWith(path + '/')) continue;
            const local = file.slice(path.length + 1);
            if (/^(?:source|script)\/.+\.(?:v|ggs)$/iu.test(local)) {
                assert.ok(pkg.sources.has(local), 'Omitted frozen source: ' + file);
            }
        }
    }
    assert.equal([...packages.values()].reduce((n, pkg) => n + pkg.sources.size, 0), count('file_count'));
    return [...packages.values()].map(pkg => JSON.stringify([
        pkg.identity,
        [...pkg.edges].map(([name, to]) => JSON.stringify([name, packages.get(to).identity])).sort(),
        [...pkg.sources].map(source => JSON.stringify(source)).sort(),
    ])).sort();
}
