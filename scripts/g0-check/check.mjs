#!/usr/bin/env node
// Build once: cargo +nightly build --locked --manifest-path scripts/g0-check/Cargo.toml --target-dir .cache/bootstrap/driver
// Run: node scripts/g0-check/check.mjs --seed <seed.node> --seed-sha256 <hex>
//      --checker .cache/bootstrap/driver/debug/g0-check.exe --checker-sha256 <hex> [--output .cache/bootstrap/<name>]
// Use the native seed for planning. The separately hashed checker calls the same revision's
// source-to-program API; it never emits, loads, or claims to validate a new generation.
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { pinSeedWorkspace, rejectLoaderOverrides, snapshotManifest } from './workspace.mjs';
import { createHash } from 'node:crypto';
import { closeSync, cpSync, openSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { basename, dirname, join, relative, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';

const { values: args } = parseArgs({ options: Object.fromEntries([
    'seed', 'seed-sha256', 'checker', 'checker-sha256', 'output',
].map(name => [name, { type: 'string' }])) });
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, '../..');
const cache = join(root, '.cache/bootstrap');
const output = resolve(args.output ?? join(cache, 'check-' + Date.now()));
assert.equal(dirname(output), cache, 'G0 output must be a new directory under .cache/bootstrap');
const input = join(output, 'input');
const digest = bytes => createHash('sha256').update(bytes).digest('hex');
const sha = path => digest(readFileSync(path));
const write = (file, data) => writeFileSync(join(output, file), JSON.stringify(data, null, 2) + '\n');
const git = (...args) => execFileSync('git', ['-C', root, ...args], { maxBuffer: 64 * 1024 ** 2 });
const rel = file => relative(output, file).split(sep).join('/');

function tool(key) {
    const file = realpathSync(args[key]);
    assert.equal(sha(file), args[key + '-sha256'], key + ' digest mismatch');
    return file;
}

rejectLoaderOverrides();
const seed = tool('seed');
const checker = tool('checker');
const lock = readFileSync(join(here, 'Cargo.lock'), 'utf8').replaceAll('\r\n', '\n');
const revision = lock.match(/rust-boost\?rev=([a-f0-9]{40})#/)[1];
const report = {
    kind: 'valkyrie.g0-source-check/v0', success: false, revision,
    seed: args['seed-sha256'], checker: args['checker-sha256'], lockDigest: digest(lock),
    worktreeHead: git('rev-parse', 'HEAD').toString().trim(),
};
function save(phase) {
    report.phase = phase;
    write('report.json', report);
    console.log(phase);
}

mkdirSync(cache, { recursive: true });
mkdirSync(output);
console.log(output);
try {
    save('freeze');
    for (const name of ['legions.von', 'projects', 'examples']) {
        cpSync(join(root, name), join(input, name), { recursive: true, filter: file => basename(file) !== '.cache' });
    }
    const files = snapshotManifest(input, output);
    const frozen = new Map(files);
    write('input.json', files);
    report.inputDigest = digest(JSON.stringify(files));
    const members = JSON.parse(execFileSync(checker, ['--frozen-members', input], {encoding: 'utf8'}));
    write('members.json', members);
    report.membersDigest = sha(join(output, 'members.json'));
    const pins = pinSeedWorkspace(output, members, frozen);
    report.seedConfigDigest = pins.digest;
    const projectDir = join(input, 'projects/legion._/projects/legion.node');
    save('seed plan');
    const api = createRequire(import.meta.url)(seed);
    assert.equal(api.legionCompilerBuildIdentity(), revision);
    // Both planners are read-only. Start the independent checker on the same
    // frozen tree and reconcile their source groups before accepting either.
    // File descriptors let the checker progress while the seed blocks Node.
    const stdout = join(output, 'checker.log');
    const stderr = join(output, 'diagnostics.log');
    const out = openSync(stdout, 'wx');
    const err = openSync(stderr, 'wx');
    let child;
    try {
        child = spawn(checker, [projectDir], { stdio: ['ignore', out, err], windowsHide: true });
    } finally {
        closeSync(out);
        closeSync(err);
    }
    const finished = new Promise(resolve => {
        child.once('error', error => resolve({ error }));
        child.once('close', (status, signal) => resolve({ status, signal }));
    });
    let plan;
    try {
        plan = api.legionPlan({ projectDir, target: 'node' });
        write('seed-plan.json', plan);
        assert(plan.ok, plan.error);
        assert.equal(plan.project, 'legion.node');
    } catch (error) {
        child.kill();
        await finished;
        throw error;
    }
    console.log(report.inputDigest, plan.sourceCount, 'files', plan.groups.length, 'groups');
    save('semantic check');
    const result = await finished;
    if (result.error) throw result.error;
    result.stdout = readFileSync(stdout, 'utf8');
    result.stderr = readFileSync(stderr, 'utf8');
    const [line, status] = result.stdout.split(/\r?\n/);
    assert(line, result.stderr || 'Checker did not return its source groups');
    const { lock: compiledLock, ...actual } = JSON.parse(line);
    assert(compiledLock.replaceAll('\r\n', '\n') === lock, 'Checker lockfile differs');
    write('checked-plan.json', actual);
    assert.equal(actual.project, plan.project);
    assert.deepEqual(actual.groups.map(({ dependencyKey, fileCount }) => ({ dependencyKey, fileCount })), plan.groups);
    const packages = new Map();
    report.sourceFiles = { workspace: 0 };
    for (const group of actual.groups) {
        const key = group.dependencyKey;
        assert(!packages.has(key), 'Duplicate package: ' + key);
        const prefix = pins.dependencies[key]?.path;
        assert.equal(rel(realpathSync.native(group.manifestDir)), prefix, 'Unexpected package source: ' + key);
        const sources = new Set();
        const checkFile = path => {
            const file = rel(realpathSync.native(path));
            assert(file.startsWith(prefix + '/') && frozen.has(file), 'Unfrozen source: ' + file);
            return file;
        };
        checkFile(join(group.manifestDir, 'legion.von'));
        for (const path of group.files) sources.add(checkFile(path));
        assert.equal(sources.size, group.fileCount, 'Source count mismatch: ' + key);
        report.sourceFiles.workspace += sources.size;
        packages.set(key, { sources, directory: group.manifestDir });
    }
    assert.equal(report.sourceFiles.workspace, plan.sourceCount);
    for (const key of ['legion.node', 'std', 'std.adaptor.windows']) {
        assert.ok(packages.get(key)?.sources.size, 'Missing checked workspace package: ' + key);
    }
    const endpoint = key => {
        const pkg = packages.get(key.dependency_key);
        assert(pkg, 'Unknown provider package: ' + key.dependency_key);
        const file = rel(realpathSync.native(join(pkg.directory, key.source_path)));
        assert(pkg.sources.has(file), 'Unchecked provider endpoint: ' + file);
        return { origin: 'workspace', file };
    };
    const bindings = actual.providers.map(({ contract_key, key, source_file }, index) => {
        const contract = endpoint(contract_key);
        const implementation = endpoint(key);
        assert.equal(implementation.file, rel(realpathSync.native(source_file)), 'Provider source mismatch');
        return { index, contract, implementation };
    });
    write('provider-sources.json', bindings);
    assert.equal(sha(join(output, '.config/legion/legions.von')), pins.digest, 'Seed configuration changed');
    assert.equal(digest(JSON.stringify(snapshotManifest(input, output))), report.inputDigest, 'Snapshot changed');
    assert.equal(sha(seed), report.seed, 'Seed changed during check');
    assert.equal(sha(checker), report.checker, 'Checker changed during check');
    report.providerSources = { workspace: bindings.length };
    report.providers = actual.providers.length;
    report.sourceBundleHash = actual.sourceBundleHash;
    console.log(report.providers, 'selected providers', report.providerSources);
    if (result.status !== 0) throw new Error(result.stderr.trim().split('\n').at(-1) || result.signal || 'Checker failed');
    assert.equal(status, 'checked');
    report.success = true;
    save('checked');
} catch (error) {
    report.error = error.message;
    save(report.phase);
    console.error(error.message);
    process.exitCode = 1;
}
