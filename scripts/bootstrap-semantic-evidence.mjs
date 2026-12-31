import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {isAbsolute, join, relative, sep} from 'node:path';

const version = 'valkyrie.bootstrap-semantics/v0';
const identityKey = /^[0-9a-f]{64}$/;
const utf8 = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true});
function decode(field) {
    assert.ok(field.length > 0 && field.length % 2 === 0 && !/[^0-9a-f]/.test(field), 'Invalid semantic evidence field');
    return utf8.decode(Buffer.from(field, 'hex'));
}

export function readArtifactEvidence(result, target, host) {
    const receipts = [];
    for (const row of result.split(/\r?\n/)) {
        if (!row.startsWith('artifact_metadata: ')) continue;
        const fields = row.slice('artifact_metadata: '.length).split(' ');
        assert.equal(fields.length, 2, 'Malformed artifact metadata');
        if (decode(fields[0]) === version) receipts.push(decode(fields[1]));
    }
    assert.equal(receipts.length, 1, 'Expected one semantic receipt for this delivery');
    const evidence = readBootstrapSemanticEvidence(receipts[0]);
    const bindings = new Map(evidence.bindings);
    assert.equal(bindings.get('target'), target, 'Wrong projection target');
    assert.equal(bindings.get('host'), host, 'Wrong host ABI');
    assert.equal(bindings.get('library'), 'node.exe', 'Wrong Node host library');
    return evidence;
}

// Check reachability from the actual export roots, including recursive uses,
// materialized closures and contracts redirected to concrete implementations.
export function readBootstrapSemanticEvidence(text) {
    const [header, ...rows] = text.replace(/\r?\n$/, '').split(/\r?\n/);
    assert.equal(header, version);
    const exports = new Map();
    const bindings = new Map();
    const functions = new Map();
    for (const row of rows) {
        const [tag, ...fields] = row.split('\t');
        const [key, ...data] = fields.map(decode);
        if (tag === 'export') {
            assert.ok(key && identityKey.test(data[0]) && data[1] === 'signed-bigint'
                && data.slice(2).every(p => ['signed-bigint', 'borrowed-utf8'].includes(p))
                && !exports.has(key), 'Invalid or duplicate export evidence');
            exports.set(key, data);
        } else if (tag === 'binding') {
            assert.ok(data.length === 1 && !bindings.has(key), 'Invalid or duplicate target binding evidence');
            bindings.set(key, data[0]);
        } else if (tag === 'function') {
            assert.ok(identityKey.test(key) && data.length && data.every(field => identityKey.test(field)) && !functions.has(key),
                'Invalid or duplicate function body evidence');
            functions.set(key, data);
        } else {
            assert.fail('Unknown semantic evidence tag: ' + tag);
        }
    }
    assert.ok(exports.size > 0 && bindings.size > 0, 'Missing export or target binding evidence');
    assert.ok(functions.size > 0, 'Missing function body evidence');
    const used = new Set(['target', 'host', 'library']);
    for (const key of used) assert.ok(bindings.has(key), 'Missing host binding: ' + key);
    const reached = new Set();
    const pending = [...exports.values()].map(([id]) => {
        const binding = bindings.get(id);
        assert.match(binding ?? '', /^body:[0-9a-f]{64}$/, 'Missing export body binding: ' + id);
        used.add(id);
        return binding.slice(5);
    });
    while (pending.length) {
        const id = pending.pop();
        if (reached.has(id)) continue;
        reached.add(id);
        assert.ok(functions.has(id), 'No body for projected function: ' + id);
        for (const call of functions.get(id).slice(1)) {
            const target = bindings.get(call);
            assert.ok(target, 'Missing binding for call: ' + call);
            used.add(call);
            if (/^body:[0-9a-f]{64}$/.test(target)) pending.push(target.slice(5));
            else {
                const representation = /^represented-body:([0-9a-f]{64}):[0-9a-f]{64}$/.exec(target);
                if (representation) pending.push(representation[1]);
                else assert.match(target, /^import:[0-9a-f]{64}:[0-9a-f]{64}$/, 'Invalid projected binding');
            }
        }
    }
    assert.equal(reached.size, functions.size, 'Unreachable body in semantic receipt');
    assert.equal(used.size, bindings.size, 'Unused binding in semantic receipt');
    const ordered = entries => Array.from(entries).sort(([left], [right]) => left < right ? -1 : left > right ? 1 : 0);
    return { exports: ordered(exports), bindings: ordered(bindings), functions: ordered(functions) };
}

// Verify the producer's request against the already frozen source bytes. The
// normalized graph is meaningful only after each stage passed this check.
// An independent reader for the data-only bootstrap manifests. Never evaluate
// a manifest as JS or infer dependency names by scanning the source text.
function readManifest(root, file, digest) {
    const bytes = readFileSync(join(root, file));
    assert.equal(createHash('sha256').update(bytes).digest('hex'), digest, 'Changed manifest: ' + file);
    const source = utf8.decode(bytes);
    const token = /\s*("(?:[^"\\]|\\.)*"|[A-Za-z_][\w.-]*|[{}[\],:])/uy;
    let next;
    function advance() {
        const current = next;
        if (token.lastIndex === source.length || !source.slice(token.lastIndex).trim()) next = undefined;
        else {
            const match = token.exec(source);
            assert.ok(match, 'Unsupported manifest token in ' + file);
            next = match[1];
        }
        return current;
    }
    function value() {
        const head = advance();
        if (head === 'true' || head === 'false' || head?.startsWith('"')) return JSON.parse(head);
        assert.ok(head === '{' || head === '[', 'Unsupported manifest value in ' + file);
        const object = head === '{';
        const result = object ? Object.create(null) : [];
        const end = object ? '}' : ']';
        while (next !== end) {
            if (object) {
                const key = advance();
                assert.match(key, /^(?:"|[A-Za-z_])/u);
                const name = key.startsWith('"') ? JSON.parse(key) : key;
                assert.ok(!Object.hasOwn(result, name), 'Duplicate manifest key: ' + name);
                assert.equal(advance(), ':');
                result[name] = value();
            } else result.push(value());
            if (next !== end) assert.equal(advance(), ',');
        }
        advance();
        return result;
    }
    advance();
    const result = value();
    assert.equal(next, undefined, 'Trailing manifest content: ' + file);
    return result;
}

function verifyDirectEdges(packages, root, snapshot, files, target) {
    const expected = new Map();
    for (const [id, pkg] of packages) {
        const [path, name, version, digest] = pkg.identity;
        const manifest = readManifest(snapshot, path + '/legion.von', digest);
        assert.equal(manifest.name, name, 'Wrong package name: ' + path);
        assert.equal(manifest.version ?? '', version, 'Wrong package version: ' + path);
        const edges = new Map();
        for (const [alias, dep] of Object.entries(manifest.dependencies ?? {})) {
            const required = typeof dep === 'string' ? dep : dep.version;
            assert.equal(required, 'workspace', 'Unsupported bootstrap dependency: ' + alias);
            edges.set(alias, dep.package ?? alias);
        }
        expected.set(id, edges);
    }
    // Platform defaults are selected at the root, independently of the edges
    // reported by the candidate. Include candidates absent from its graph.
    let sdk;
    for (const [path, digest] of files) {
        if (!/^projects\/std\.adaptors\._\/[^/]+\/legion\.von$/u.test(path)) continue;
        const manifest = readManifest(snapshot, path, digest);
        const vendor = manifest.sdk_vendor;
        if (vendor?.kind !== 'distribution-default' || (vendor.targets?.length && !vendor.targets.includes(target))) continue;
        assert.equal(sdk, undefined, 'Ambiguous default SDK');
        sdk = manifest.name;
        assert.equal(packages.get(packages.get(root).edges.get(sdk))?.identity[0] + '/legion.von', path, 'Missing or incorrect SDK');
    }
    if (sdk) expected.get(root).set(sdk, sdk);
    for (const [id, pkg] of packages) {
        const actual = new Map([...pkg.edges].map(([alias, to]) => [alias, packages.get(to).identity[1]]));
        assert.deepEqual(actual, expected.get(id), 'Wrong direct dependencies: ' + pkg.identity[0]);
    }
}

export function verifyBootstrapPackageGraph(request, snapshotRoot, expectedRoot, frozenFiles, members) {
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
        assert.equal(path, members.get(name), 'Unexpected workspace package: ' + name);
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
                assert.ok(/^(?:source|script)\/.+\.(?:v|ggs|s)$/iu.test(file) && !file.includes('\\')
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
            if (/^(?:source|script)\/.+\.(?:v|ggs|s)$/iu.test(local)) {
                assert.ok(pkg.sources.has(local), 'Omitted frozen source: ' + file);
            }
        }
    }
    assert.equal([...packages.values()].reduce((n, pkg) => n + pkg.sources.size, 0), count('file_count'));
    verifyDirectEdges(packages, root, snapshotRoot, frozenFiles, field('canonical_target'));
    return [...packages.values()].map(pkg => JSON.stringify([
        pkg.identity,
        [...pkg.edges].map(([name, to]) => JSON.stringify([name, packages.get(to).identity])).sort(),
        [...pkg.sources].map(source => JSON.stringify(source)).sort(),
    ])).sort();
}
