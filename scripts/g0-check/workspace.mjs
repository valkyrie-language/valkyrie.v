import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {lstatSync, mkdirSync, readFileSync, readdirSync, realpathSync, writeFileSync} from 'node:fs';
import {extname, isAbsolute, join, relative, resolve, sep} from 'node:path';

const digest = bytes => createHash('sha256').update(bytes).digest('hex');

export function rejectLoaderOverrides() {
    assert.ok(!['NODE_OPTIONS', 'NODE_PATH', 'VALKYRIE_NATIVE'].some(key => process.env[key])
        && !process.execArgv.some(arg => /^(-r|--(require|import|loader|experimental-loader)(=|$))/.test(arg)),
        'Run bootstrap without Node loader or native addon overrides');
}

export function checkedMembers(bytes, expectedDigest) {
    assert.equal(digest(bytes), expectedDigest, 'Checked workspace members changed');
    return new Map(Object.entries(JSON.parse(bytes)));
}

export function checkedWorkspace(bytes, expectedDigest) {
    assert.equal(digest(bytes), expectedDigest, 'G0 source check changed');
    const checked = JSON.parse(bytes);
    assert.equal(checked.kind, 'valkyrie.g0-source-check/v0');
    assert.ok(checked.success === true && checked.phase === 'checked' && !checked.error && !checked.hostSdk,
        'Expected workspace-only G0 check');
    assert.match(checked.revision, /^[0-9a-f]{40}$/);
    for (const key of ['seed', 'checker', 'lockDigest', 'membersDigest', 'seedConfigDigest', 'inputDigest']) {
        assert.match(checked[key], /^[0-9a-f]{64}$/, 'Invalid G0 digest: ' + key);
    }
    assert.ok(Number.isSafeInteger(checked.sourceFiles?.workspace) && checked.sourceFiles.workspace > 0);
    assert.deepEqual(checked.sourceFiles, {workspace: checked.sourceFiles.workspace});
    assert.ok(Number.isSafeInteger(checked.providers) && checked.providers >= 0);
    assert.deepEqual(checked.providerSources, {workspace: checked.providers});
    return checked;
}

// Recheck the original G0 evidence without loading a seed into a later stage.
export function verifyWorkspaceCheck(bytes, report, files) {
    const checked = checkedWorkspace(bytes, report.sourceCheck);
    assert.equal(report.kind, 'valkyrie.bootstrap.g0-g3/v0');
    assert.ok(!report.hostSdk && !report.generations[1]?.hostSdkDigest);
    assert.equal(report.generations[0].generation, 'G0');
    assert.equal(checked.seed, report.generations[0].artifactDigest);
    assert.equal(checked.revision, report.generations[0].identity);
    assert.equal(checked.membersDigest, report.membersDigest);
    assert.equal(checked.seedConfigDigest, report.seedConfigDigest);
    assert.equal(checked.inputDigest, report.checkedInputDigest);
    assert.equal(checked.inputDigest, digest(JSON.stringify(files.map(([path, sha]) => ['input/' + path, sha]))));
}

export function contained(base, path, suffix) {
    assert.equal(typeof path, 'string');
    assert.ok(lstatSync(base).isDirectory(), 'Expected an independent delivery directory');
    const file = realpathSync(resolve(base, path));
    const rel = relative(realpathSync(base), file);
    assert.ok(rel && !isAbsolute(rel) && rel !== '..' && !rel.startsWith('..' + sep), 'Artifact escaped its delivery: ' + path);
    const item = lstatSync(resolve(base, path));
    assert.ok(item.isFile() && item.nlink === 1, 'Expected an independent delivery file: ' + path);
    if (suffix) assert.equal(extname(file), suffix);
    return {file, rel: rel.split(sep).join('/')};
}

export function readSeedDelivery(out, artifact) {
    const {file, rel} = contained(out, artifact, '.node');
    const bytes = readFileSync(contained(out, '.nyar-delivery.json').file);
    const delivery = JSON.parse(bytes);
    assert.equal(delivery.schema_version, 1);
    let artifactDigest;
    for (const name of [rel, 'run-contracts.txt', 'compile-evidence.txt']) {
        const entries = delivery.files.filter(item => item.name === name);
        assert.equal(entries.length, 1, 'Expected one delivery entry: ' + name);
        const actual = digest(readFileSync(contained(out, name).file));
        assert.equal(actual, entries[0].sha256, 'G1 delivery file changed: ' + name);
        if (name === rel) artifactDigest = actual;
    }
    return {file, rel, artifactDigest, deliveryDigest: digest(bytes)};
}

// Consumers of G1 may run after a failed G2. Only use the sealed G1 receipt.
export function readCheckedG1(chain, expectedDigest) {
    rejectLoaderOverrides();
    const bytes = readFileSync(join(chain, 'G1-report.json'));
    assert.equal(digest(bytes), expectedDigest, 'G1 receipt changed');
    const receipt = JSON.parse(bytes);
    assert.equal(receipt.phase, 'G1: complete');
    assert.ok(!receipt.error && receipt.success === false);
    assert.equal(receipt.target, 'x86_64-pc-windows-msvc');
    assert.equal(receipt.hostAbi, 'node-api');
    assert.equal(receipt.generations.length, 2);
    const [seed, predecessor] = receipt.generations;
    assert.equal(predecessor.generation, 'G1');
    assert.notEqual(predecessor.artifactDigest, seed.artifactDigest);
    assert.equal(predecessor.compilerDigest, seed.artifactDigest);
    assert.equal(predecessor.inputDigest, receipt.inputDigest);
    const delivery = readSeedDelivery(join(chain, 'G1'), predecessor.artifact);
    assert.equal(delivery.deliveryDigest, predecessor.deliveryDigest);
    assert.equal(delivery.artifactDigest, predecessor.artifactDigest);
    assert.equal(receipt.inputManifest, 'frozen-input.json');
    const manifestBytes = readFileSync(join(chain, receipt.inputManifest));
    assert.equal(digest(manifestBytes), receipt.manifestDigest);
    const manifest = JSON.parse(manifestBytes);
    const {files} = manifest;
    assert.deepEqual(manifest, {format: 'valkyrie.bootstrap-input/v0', target: receipt.target, hostAbi: receipt.hostAbi,
        inputDigest: receipt.inputDigest, files});
    assert.equal(digest(JSON.stringify(files)), receipt.inputDigest);
    verifyWorkspaceCheck(readFileSync(join(chain, 'G0-report.json')), receipt, files);
    const members = checkedMembers(readFileSync(join(chain, 'members.json')), receipt.membersDigest);
    return {receipt, predecessor, compiler: delivery.file, files, members};
}

export function snapshotManifest(dir, base = dir) {
    assert.ok(lstatSync(dir).isDirectory(), 'Expected a real snapshot directory');
    const files = [];
    function walk(folder) {
        for (const entry of readdirSync(folder, {withFileTypes: true})) {
            const path = join(folder, entry.name);
            if (entry.isDirectory()) {
                if (entry.name !== '.cache') walk(path);
            } else {
                assert.ok(entry.isFile(), 'Unsupported snapshot entry: ' + path);
                files.push([relative(base, path).split(sep).join('/'), digest(readFileSync(path))]);
            }
        }
    }
    walk(dir);
    return files.sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0);
}

// Regenerate the path-only configuration from the checked workspace members.
export function pinSeedWorkspace(output, members, files) {
    const dependencies = Object.create(null);
    for (const [name, path] of Object.entries(members)) {
        assert.ok(name && typeof path === 'string' && path && !/[\\:]/.test(path)
            && path.split('/').every(part => part && part !== '.' && part !== '..')
            && files.has('input/' + path + '/legion.von'), 'Unfrozen workspace member: ' + name);
        dependencies[name] = {source: 'path', path: 'input/' + path};
    }
    for (const key of ['legion.node', 'std', 'std.adaptor.windows']) {
        assert.ok(dependencies[key], 'Missing workspace member: ' + key);
    }
    const config = join(output, '.config/legion');
    mkdirSync(config, {recursive: true});
    const source = JSON.stringify({dependencies}, null, 2) + '\n';
    writeFileSync(join(config, 'legions.von'), source, {flag: 'wx'});
    return {dependencies, digest: digest(source)};
}
