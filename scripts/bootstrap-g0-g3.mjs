#!/usr/bin/env node
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { basename, dirname, extname, isAbsolute, join, relative, resolve, sep } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { readBootstrapSemanticEvidence } from './bootstrap-semantic-evidence.mjs';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const [seedArg, outputArg] = process.argv.slice(2);
if (!seedArg || !outputArg) throw new Error('Usage: node bootstrap-g0-g3.mjs <installed legion.mjs> <new output directory>');
const seed = resolve(seedArg);
const output = resolve(outputArg);
const target = 'x86_64-pc-windows-msvc';
const hostAbi = 'node-api';
const started = Date.now();
const digest = value => createHash('sha256').update(value).digest('hex');
const hash = file => digest(readFileSync(file));
const sha256 = /^[0-9a-f]{64}$/;
const env = { ...process.env };
for (const key of ['NODE_OPTIONS', 'NODE_PATH', 'VALKYRIE_NATIVE']) delete env[key];
if (['NODE_OPTIONS', 'NODE_PATH', 'VALKYRIE_NATIVE'].some(key => process.env[key])) {
    throw new Error('Run bootstrap without Node loader or native addon overrides');
}
assert.ok(!existsSync(output), 'Bootstrap output must be a new directory');
mkdirSync(output, { recursive: true });
const reportPath = join(output, 'g0-g3-report.json');
const snapshot = join(output, 'input');
const projectIn = input => join(input, 'projects', 'legion._', 'projects', 'legion.node');
const gates = Object.fromEntries([
    'artifact_generation', 'provenance', 'loadability', 'execution', 'semantic_stability',
].map(key => [key, false]));
const report = {
    kind: 'valkyrie.bootstrap.g0-g3/v0', target, hostAbi, success: false,
    generations: [], gates: [], hard_gates: [], advisory_evidence: [],
};

function save(phase) {
    report.phase = phase;
    report.hard_gates = Object.entries(gates).map(([name, passed]) => ({ name, status: passed ? '通过' : '未通过' }));
    report.elapsedMs = Date.now() - started;
    writeFileSync(reportPath, JSON.stringify(report, null, 2) + '\n');
    console.log(phase);
}

function snapshotManifest(input) {
    const files = [];
    function walk(dir) {
        for (const entry of readdirSync(dir, { withFileTypes: true })) {
            if (entry.isDirectory() && entry.name === '.cache') continue;
            const path = join(dir, entry.name);
            if (entry.isDirectory()) walk(path);
            else if (entry.isFile()) files.push(relative(input, path).split(sep).join('/'));
            else throw new Error('Unsupported source entry: ' + path);
        }
    }
    walk(input);
    return files.sort().map(file => [file, hash(join(input, file))]);
}

function verifyInput(input) {
    assert.equal(digest(JSON.stringify(snapshotManifest(input))), report.inputDigest, 'Frozen source inputs changed');
}

function inputFor(generation) {
    const input = join(output, generation + '-input');
    cpSync(snapshot, input, { recursive: true });
    verifyInput(input);
    return input;
}

function run(args, phase, native) {
    save(phase);
    const result = spawnSync(process.execPath, args, {
        cwd: output, stdio: 'inherit', env: native ? { ...env, VALKYRIE_NATIVE: native } : env,
    });
    if (result.error || result.status !== 0) {
        throw new Error(phase + ': ' + (result.error?.message ?? result.signal ?? result.status));
    }
}

function contained(base, path, suffix) {
    assert.equal(typeof path, 'string');
    const file = realpathSync(resolve(base, path));
    const rel = relative(realpathSync(base), file);
    assert.ok(rel && !isAbsolute(rel) && rel !== '..' && !rel.startsWith('..' + sep), 'Artifact escaped its delivery: ' + path);
    if (suffix) assert.equal(extname(file), suffix);
    return { file, rel: rel.split(sep).join('/') };
}

function field(text, name) {
    const prefix = name + ': ';
    const values = text.split(/\r?\n/).filter(row => row.startsWith(prefix));
    assert.equal(values.length, 1, 'Expected one receipt field: ' + name);
    return values[0].slice(prefix.length);
}

function packageGraph(request, input) {
    const packages = new Map();
    let item;
    for (const line of request.split(/\r?\n/)) {
        if (line.startsWith('package_id: ')) {
            const id = line.slice('package_id: '.length);
            const [dir, name, ...extra] = id.split('|');
            const path = relative(input, resolve(dir)).split(sep).join('/');
            assert.ok(name && extra.length === 0 && path && !isAbsolute(path) && path !== '..' && !path.startsWith('../'), 'Invalid package identity');
            assert.ok(!packages.has(id), 'Duplicate package identity');
            item = { identity: [path, name], edges: [], sources: [] };
            packages.set(id, item);
        } else if (line.startsWith('package_dependency.')) {
            const match = /^package_dependency\.([^:]+): (.+)$/.exec(line);
            assert.ok(item && match, 'Malformed package edge');
            item.edges.push(match.slice(1));
        } else if (line.startsWith('source: ')) {
            const match = /^source: ([0-9a-f]{64}) (.+)$/.exec(line);
            assert.ok(item && match, 'Malformed source receipt');
            item.sources.push(JSON.stringify(match.slice(1)));
        }
    }
    assert.ok(packages.size > 1 && packages.has(field(request, 'root_package_id')), 'Missing package closure');
    assert.equal(packages.size, Number(field(request, 'package_count')));
    assert.equal([...packages.values()].reduce((n, pkg) => n + pkg.sources.length, 0), Number(field(request, 'file_count')));
    return [...packages.values()].map(pkg => JSON.stringify([
        pkg.identity,
        pkg.edges.map(([name, id]) => {
            assert.ok(packages.has(id), 'Unbound package dependency: ' + id);
            return JSON.stringify([name, packages.get(id).identity]);
        }).sort(),
        pkg.sources.sort(),
    ])).sort();
}

function readVDelivery(out) {
    const dir = join(out, target);
    const request = readFileSync(join(dir, 'backend-request.txt'), 'utf8');
    const result = readFileSync(join(dir, 'backend-result.txt'), 'utf8');
    assert.equal(field(request, 'canonical_target'), target);
    assert.equal(field(request, 'host_abi'), hostAbi);
    assert.equal(field(result, 'success'), 'true');
    const { file, rel } = contained(dir, field(result, 'artifact_path'), '.node');
    const artifactDigest = hash(file);
    assert.equal(artifactDigest, field(result, 'artifact_sha256'));
    return { file, rel: target + '/' + rel, artifactDigest, request };
}

const buildProgram = [
    'const a = require(process.argv[1]);',
    'if (typeof a.buildProject !== "function") throw new Error("Missing buildProject export");',
    'if (a.buildProject(process.argv[2], "node", process.argv[3], true) !== 0n) process.exitCode = 1;',
].join('');

function buildWith(previous, generation) {
    const out = join(output, generation);
    const input = inputFor(generation);
    mkdirSync(out);
    assert.equal(hash(previous.file), previous.artifactDigest);
    run(['-e', buildProgram, previous.file, projectIn(input), out], generation + ': build compiler');
    verifyInput(input);
    assert.equal(hash(previous.file), previous.artifactDigest);
    const delivery = readVDelivery(out);
    assert.notEqual(delivery.artifactDigest, report.generations[0].artifactDigest, 'Seed artifact substituted');
    report.generations.push({
        generation, artifact: delivery.rel, artifactDigest: delivery.artifactDigest,
        compilerDigest: previous.artifactDigest, inputDigest: report.inputDigest,
    });
    return { ...delivery, out, input };
}

try {
    save('Freeze inputs');
    cpSync(join(root, 'legions.von'), join(snapshot, 'legions.von'));
    for (const tree of ['projects', 'examples']) {
        const from = join(root, tree);
        if (existsSync(from)) cpSync(from, join(snapshot, tree), {
            recursive: true, filter: source => basename(source) !== '.cache',
        });
    }
    const manifest = snapshotManifest(snapshot);
    report.inputDigest = digest(JSON.stringify(manifest));
    report.inputManifest = 'frozen-input.json';
    writeFileSync(join(output, report.inputManifest), JSON.stringify({
        format: 'valkyrie.bootstrap-input/v0', target, hostAbi, inputDigest: report.inputDigest, files: manifest,
    }, null, 2) + '\n');
    const require = createRequire(seed);
    const api = await import(pathToFileURL(require.resolve('@nyar/valkyrie/legion')).href);
    const native = realpathSync(api.legionNativePath());
    const identity = api.legionCompilerBuildIdentity();
    assert.match(identity, /^[a-f0-9]{40}$/);
    const g0Digest = hash(native);
    report.generations.push({ generation: 'G0', artifact: native, artifactDigest: g0Digest, identity });
    const g1Out = join(output, 'G1');
    const g1Input = inputFor('G1');
    run([seed, 'build', projectIn(g1Input), '--target', 'node', '--output', g1Out], 'G1: build compiler', native);
    verifyInput(g1Input);
    assert.equal(hash(native), g0Digest);
    const contract = api.readExecutionManifest(g1Out);
    assert.equal(contract?.compiler_build_identity, identity);
    assert.equal(contract.target, target);
    assert.equal(contract.artifact_kind, 'library');
    const exports = contract.library_exports.filter(entry => entry.logical_name === 'buildProject');
    assert.equal(exports.length, 1);
    const entry = exports[0];
    assert.equal(entry.abi, hostAbi);
    assert.equal(entry.signature_available, true);
    assert.deepEqual(entry.parameters, ['utf8', 'utf8', 'utf8', 'bool']);
    assert.equal(entry.returns, 'i64');
    const { file, rel } = contained(g1Out, entry.physical_artifact, '.node');
    const artifactDigest = hash(file);
    assert.notEqual(artifactDigest, g0Digest);
    const delivery = JSON.parse(readFileSync(join(g1Out, '.nyar-delivery.json'), 'utf8'));
    assert.equal(delivery.schema_version, 1);
    for (const name of [rel, 'run-contracts.txt', 'compile-evidence.txt']) {
        const [item, ...duplicates] = delivery.files.filter(item => item.name === name);
        assert.ok(item && !duplicates.length && sha256.test(item.sha256));
        assert.equal(hash(contained(g1Out, name).file), item.sha256);
    }
    report.generations.push({ generation: 'G1', artifact: rel, artifactDigest, compilerDigest: g0Digest, inputDigest: report.inputDigest });
    const g2 = buildWith({ file, artifactDigest }, 'G2');
    const g3 = buildWith(g2, 'G3');
    gates.artifact_generation = true;
    verifyInput(snapshot);
    gates.provenance = true;
    const fixture = join(output, 'fixture');
    for (const name of ['app', 'lib']) mkdirSync(join(fixture, name, 'source'), { recursive: true });
    writeFileSync(join(fixture, 'legions.von'), '{ members: ["app", "lib"] }\n');
    writeFileSync(join(fixture, 'app', 'legion.von'), '{ name: "sample", product: "child", version: "workspace", artifact: "library", dependencies: { math: { version: "workspace" } }, build: [{ target: "' + target + '" }] }\n');
    writeFileSync(join(fixture, 'lib', 'legion.von'), '{ name: "math", version: "workspace", build: [{ target: "' + target + '" }] }\n');
    writeFileSync(join(fixture, 'app', 'source', 'main.v'), 'namespace sample;\nusing math.{adjust};\n[export]\nmicro pick_number(value: i64) -> i64 { return adjust(value) }\n');
    writeFileSync(join(fixture, 'lib', 'source', 'math.v'), 'namespace math;\nmicro adjust(value: i64) -> i64 { return value + 35 }\n');
    for (const [name, item] of [['G2', g2], ['G3', g3]]) {
        const fixtureOut = join(output, name + '-fixture');
        mkdirSync(fixtureOut);
        run(['-e', buildProgram, item.file, join(fixture, 'app'), fixtureOut], name + ': load and build a two-package fixture');
        const fixtureDelivery = readVDelivery(fixtureOut);
        run(['-e', 'const a=require(process.argv[1]); if (a.pickNumber(7n)!==42n) process.exitCode=1;', fixtureDelivery.file], name + ': execute fixture output');
    }
    gates.execution = true;
    save('Compare G2 and G3 semantic evidence');
    for (const [index, item] of [[2, g2], [3, g3]]) {
        const path = join(item.out, target, 'bootstrap-semantics.txt');
        const evidence = readBootstrapSemanticEvidence(readFileSync(path, 'utf8'));
        const loadedNames = evidence.exports.map(([name]) => name);
        run(['-e', 'const a=require(process.argv[1]); const names=JSON.parse(process.argv[2]); if(JSON.stringify(Object.keys(a).sort())!==JSON.stringify(names)||names.some(n=>typeof a[n]!=="function")) process.exitCode=1;', item.file, JSON.stringify(loadedNames.sort())], 'G' + index + ': verify loaded export surface');
        report.generations[index].semanticDigest = digest(JSON.stringify([
            packageGraph(item.request, item.input), evidence.exports, evidence.bindings, evidence.functions,
        ]));
    }
    gates.loadability = true;
    gates.semantic_stability = report.generations[2].semanticDigest === report.generations[3].semanticDigest;
    assert.ok(gates.semantic_stability, 'G2 and G3 semantic evidence differs');
    report.success = true;
    save('Complete');
} catch (error) {
    report.error = error.message;
    save(report.phase);
    console.error(error.message);
    process.exitCode = 1;
}
