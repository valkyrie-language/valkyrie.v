#!/usr/bin/env node
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { cpSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { basename, dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { readArtifactEvidence, verifyBootstrapPackageGraph } from './bootstrap-semantic-evidence.mjs';
import { writeNodeArithmeticFixture } from './bootstrap-lib.mjs';
import { parseArgs } from 'node:util';
import { checkedMembers, checkedWorkspace, contained, pinSeedWorkspace, readSeedDelivery, rejectLoaderOverrides,
    snapshotManifest, verifyWorkspaceCheck } from './g0-check/workspace.mjs';

// One process per generation. Each build has a fresh input and an exclusive
// output directory. Only G1 accepts a seed.
const cache = resolve(dirname(fileURLToPath(import.meta.url)), '../.cache/bootstrap');
const workBudgets = new Map([
    ['specialization-budget', 'specialization_budget'],
    ['type-application-budget', 'type_application_budget'],
]);
const { positionals, values: args } = parseArgs({
    allowPositionals: true,
    options: { ...Object.fromEntries([...workBudgets.keys()].map(key => [key, {type: 'string'}])),
        seed: {type: 'string'}, check: {type: 'string'}, 'check-sha256': {type: 'string'}, 'previous-sha256': {type: 'string'} },
});
const [stage, name] = positionals;
assert.ok(positionals.length === 2 && ['G1', 'G2', 'G3', 'verify'].includes(stage) && /^[a-zA-Z0-9_-]+$/.test(name),
    'Usage: bootstrap-g0-g3.mjs G1 <run-name> --seed <addon> --check <checked-directory> --check-sha256 <hash> [--specialization-budget <count>] [--type-application-budget <count>] or G2|G3|verify <run-name> --previous-sha256 <report hash>');
const output = join(cache, name);
const target = 'x86_64-pc-windows-msvc';
const hostAbi = 'node-api';
const started = Date.now();
const digest = value => createHash('sha256').update(value).digest('hex');
const hash = file => digest(readFileSync(file));
const sha256 = /^[0-9a-f]{64}$/;
const env = Object.fromEntries(Object.entries(process.env).filter(([key]) =>
    /^(path|systemroot|windir|comspec|pathext|number_of_processors|processor_architecture|os|lang|lc_all)$/i.test(key)));
rejectLoaderOverrides();
if (stage === 'G1') {
    assert.deepEqual(Object.keys(args).filter(key => !workBudgets.has(key)).sort(), ['check', 'check-sha256', 'seed']);
    for (const key of workBudgets.keys()) {
        const count = args[key];
        if (count !== undefined) assert.ok(/^(0|[1-9][0-9]*)$/.test(count) && BigInt(count) <= 0x7fffffffffffffffn, 'Invalid ' + key);
    }
    mkdirSync(output);
} else {
    assert.deepEqual(Object.keys(args), ['previous-sha256'], 'Expected predecessor receipt hash only');
    assert.equal(dirname(realpathSync(output)), realpathSync(cache));
}
const reportPath = join(output, 'g0-g3-report.json');
const snapshot = join(output, 'input');
const projectIn = input => join(input, 'projects', 'legion._', 'projects', 'legion.node');
const read = file => JSON.parse(readFileSync(file, 'utf8'));
const gates = Object.fromEntries([
    'artifact_generation', 'provenance', 'loadability', 'execution', 'semantic_stability',
].map(key => [key, false]));
function predecessor() {
    const bytes = readFileSync(reportPath);
    assert.equal(digest(bytes), args['previous-sha256'], 'Predecessor receipt changed');
    return JSON.parse(bytes);
}
function verifyHistory(latest, count) {
    let current = latest;
    for (let i = count; i > 0; i--) {
        assert.equal(current.phase, 'G' + i + ': complete', 'Predecessor is incomplete');
        assert.ok(!current.error && current.success === false);
        assert.ok(!current.hostSdk && !current.generations[1]?.hostSdkDigest && sha256.test(current.membersDigest),
            'Expected workspace-only bootstrap history');
        for (const key of ['kind', 'target', 'hostAbi', 'languageOptions', 'sourceCheck', 'membersDigest',
            'seedConfigDigest', 'checkedInputDigest', 'inputDigest', 'inputManifest', 'manifestDigest']) {
            assert.deepEqual(current[key], latest[key], 'Bootstrap policy or inputs changed: ' + key);
        }
        assert.deepEqual(current.generations, latest.generations.slice(0, i + 1), 'Generation history changed');
        if (i === 1) break;
        const prior = readFileSync(join(output, 'G' + (i - 1) + '-report.json'));
        assert.equal(digest(prior), current.previousDigest, 'Prior stage receipt changed');
        current = JSON.parse(prior);
    }
}
const report = stage === 'G1' ? {
    kind: 'valkyrie.bootstrap.g0-g3/v0', target, hostAbi, success: false,
    languageOptions: Object.fromEntries([...workBudgets].filter(([key]) => args[key] !== undefined)
        .map(([key, name]) => [name, args[key]])),
    generations: [], gates: [], hard_gates: [], advisory_evidence: [],
} : predecessor();
const expected = ['G1', 'G2', 'G3', 'verify'].indexOf(stage);
if (expected) {
    assert.equal(report.kind, 'valkyrie.bootstrap.g0-g3/v0');
    assert.equal(report.phase, 'G' + expected + ': complete', 'Predecessor is incomplete');
    assert.equal(report.generations.length, expected + 1);
    assert.equal(report.target, target);
    assert.equal(report.hostAbi, hostAbi);
    assert.ok(!report.error && !report.success);
    assert.equal(hash(join(output, 'G' + expected + '-report.json')), args['previous-sha256'], 'Stage receipt changed');
    verifyHistory(report, expected);
    assert.equal(report.inputManifest, 'frozen-input.json');
    assert.equal(hash(join(output, report.inputManifest)), report.manifestDigest, 'Frozen manifest changed');
    report.previousDigest = args['previous-sha256'];
}
const elapsed = report.elapsedMs ?? 0;
function save(phase) {
    report.phase = phase;
    report.hard_gates = Object.entries(gates).map(([name, passed]) => ({ name, status: passed ? '通过' : '未通过' }));
    report.elapsedMs = elapsed + Date.now() - started;
    writeFileSync(reportPath, JSON.stringify(report, null, 2) + '\n');
    console.log(phase);
}

function verifyInput(input) {
    const files = snapshotManifest(input);
    assert.equal(digest(JSON.stringify(files)), report.inputDigest, 'Frozen source inputs changed');
    return files;
}

function copySources(source, dest) {
    cpSync(source, dest, {recursive: true, filter: path => basename(path) !== '.cache'});
}

function inputFor(generation) {
    const input = join(output, generation + '-input');
    mkdirSync(input);
    copySources(snapshot, input);
    verifyInput(input);
    return input;
}

function run(args, phase) {
    save(phase);
    const scratch = join(output, 'process-' + stage + '-' + processIndex++);
    mkdirSync(scratch);
    const isolated = { ...env };
    for (const key of ['TEMP', 'TMP', 'TMPDIR', 'APPDATA', 'LOCALAPPDATA', 'USERPROFILE', 'HOME']) isolated[key] = scratch;
    const result = spawnSync(process.execPath, args, {
        cwd: scratch, stdio: 'inherit', env: isolated,
    });
    if (result.error || result.status !== 0) {
        throw new Error(phase + ': ' + (result.error?.message ?? result.signal ?? result.status));
    }
}

function field(text, name) {
    const prefix = name + ': ';
    const values = text.split(/\r?\n/).filter(row => row.startsWith(prefix));
    assert.equal(values.length, 1, 'Expected one receipt field: ' + name);
    return values[0].slice(prefix.length);
}

function readVDelivery(out, policy = report.languageOptions) {
    const dir = join(out, target);
    const request = readFileSync(join(dir, 'backend-request.txt'), 'utf8');
    const result = readFileSync(join(dir, 'backend-result.txt'), 'utf8');
    assert.equal(field(request, 'canonical_target'), target);
    assert.equal(field(request, 'host_abi'), hostAbi);
    const options = request.split(/\r?\n/).filter(row => row.startsWith('language_option.'));
    const expected = Object.entries(policy).map(([key, value]) => 'language_option.' + key + ': ' + value);
    assert.deepEqual(options.sort(), expected.sort());
    assert.equal(field(result, 'success'), 'true');
    const { file, rel } = contained(dir, field(result, 'artifact_path'), '.node');
    const artifactDigest = hash(file);
    assert.equal(artifactDigest, field(result, 'artifact_sha256'));
    const evidence = readArtifactEvidence(result, target, hostAbi);
    const evidenceDigest = digest(JSON.stringify(evidence));
    return { file, rel: target + '/' + rel, artifactDigest, request, evidence, evidenceDigest };
}

const buildProgram = [
    'const a = require(process.argv[1]);',
    'if (typeof a.buildProject !== "function") throw new Error("Missing buildProject export");',
    'if (a.buildProject(process.argv[2], "node", process.argv[3], JSON.stringify({buildHost:process.argv[4],verbose:true,languageOptions:JSON.parse(process.argv[5])})) !== 0n) process.exitCode = 1;',
].join('');

function buildWith(previous, generation, frozen, members) {
    const out = join(output, generation);
    const input = inputFor(generation);
    mkdirSync(out);
    assert.equal(hash(previous.file), previous.artifactDigest);
    run(['-e', buildProgram, previous.file, projectIn(input), out, target, JSON.stringify(report.languageOptions)], generation + ': build compiler');
    verifyInput(input);
    assert.equal(hash(previous.file), previous.artifactDigest);
    const delivery = readVDelivery(out);
    const graph = verifyBootstrapPackageGraph(delivery.request, input, projectIn(input), frozen, members);
    assert.notEqual(delivery.artifactDigest, report.generations[0].artifactDigest, 'Seed artifact substituted');
    report.generations.push({
        generation, artifact: delivery.rel, artifactDigest: delivery.artifactDigest,
        evidenceDigest: delivery.evidenceDigest, graphDigest: digest(JSON.stringify(graph)),
        compilerDigest: previous.artifactDigest, inputDigest: report.inputDigest,
    });
    return { ...delivery, out, graph };
}

function buildFirst() {
    save('Verify G0 source check');
    const check = realpathSync(args.check);
    assert.equal(dirname(check), realpathSync(cache), 'Expected G0 check under .cache/bootstrap');
    const receipt = join(check, 'report.json');
    const bytes = readFileSync(receipt);
    const checked = checkedWorkspace(bytes, args['check-sha256']);
    const memberBytes = readFileSync(join(check, 'members.json'));
    const members = checkedMembers(memberBytes, checked.membersDigest);
    writeFileSync(join(output, 'members.json'), memberBytes, {flag: 'wx'});
    const lock = readFileSync(new URL('./g0-check/Cargo.lock', import.meta.url), 'utf8').replaceAll('\r\n', '\n');
    assert.equal(digest(lock), checked.lockDigest, 'G0 dependency lock changed');
    assert.equal(checked.revision, lock.match(/rust-boost\?rev=([a-f0-9]{40})#/)[1]);
    const native = realpathSync(args.seed);
    const g0Digest = hash(native);
    assert.equal(g0Digest, checked.seed);
    const api = createRequire(import.meta.url)(native);
    const identity = api.legionCompilerBuildIdentity();
    assert.equal(identity, checked.revision);
    report.sourceCheck = args['check-sha256'];
    writeFileSync(join(output, 'G0-report.json'), bytes, {flag: 'wx'});
    report.generations.push({ generation: 'G0', artifact: native, artifactDigest: g0Digest, identity });
    copySources(join(check, 'input'), snapshot);
    const manifest = snapshotManifest(snapshot);
    const checkedFiles = manifest.map(([path, sha]) => ['input/' + path, sha]);
    assert.equal(digest(JSON.stringify(checkedFiles)), checked.inputDigest);
    report.checkedInputDigest = checked.inputDigest;
    report.inputDigest = digest(JSON.stringify(manifest));
    report.inputManifest = 'frozen-input.json';
    writeFileSync(join(output, report.inputManifest), JSON.stringify({
        format: 'valkyrie.bootstrap-input/v0', target, hostAbi, inputDigest: report.inputDigest, files: manifest,
    }, null, 2) + '\n');
    report.manifestDigest = hash(join(output, report.inputManifest));
    const g1Out = join(output, 'G1');
    const host = join(output, 'G0-host');
    mkdirSync(host);
    report.membersDigest = checked.membersDigest;
    report.seedConfigDigest = pinSeedWorkspace(host, Object.fromEntries(members), new Map(checkedFiles)).digest;
    assert.equal(report.seedConfigDigest, checked.seedConfigDigest, 'Seed configuration differs from checked members');
    const config = '.config/legion/legions.von';
    const g1Input = join(host, 'input');
    copySources(snapshot, g1Input);
    function verifyHost() {
        verifyInput(g1Input);
        assert.equal(hash(join(host, config)), checked.seedConfigDigest);
        assert.equal(hash(native), g0Digest);
    }
    verifyHost();
    mkdirSync(g1Out);
    save('G1: build compiler');
    const result = api.legionBuild({projectDir: projectIn(g1Input), target: 'node', outputDir: g1Out});
    verifyHost();
    assert.ok(result.ok, result.error);
    const freshness = api.legionCheckArtifactFresh(g1Out, 'node', projectIn(g1Input));
    assert.ok(freshness?.fresh && freshness.level === 'fully-verified', freshness?.reason ?? 'Unverified G1 delivery');
    const contract = api.legionReadExecutionManifest(g1Out);
    assert.equal(contract?.compilerBuildIdentity, identity);
    assert.equal(contract.target, target);
    assert.equal(contract.artifactKind, 'library');
    const exports = contract.libraryExports.filter(entry => entry.logicalName === 'buildProject');
    assert.equal(exports.length, 1);
    const entry = exports[0];
    assert.equal(entry.abi, hostAbi);
    assert.equal(entry.signatureAvailable, true);
    assert.deepEqual(entry.parameters, ['utf8', 'utf8', 'utf8', 'utf8']);
    assert.equal(entry.returns, 'i64');
    const {file, rel, artifactDigest, deliveryDigest} = readSeedDelivery(g1Out, entry.physicalArtifact);
    assert.notEqual(artifactDigest, g0Digest);
    report.generations.push({ generation: 'G1', artifact: rel, artifactDigest, compilerDigest: g0Digest,
        inputDigest: report.inputDigest, deliveryDigest });
    run(['-e', 'if(typeof require(process.argv[1]).buildProject!=="function") process.exitCode=1;', file], 'G1: load compiler');
    assert.equal(hash(file), artifactDigest);
}

function previous(index, frozen, members) {
    const generation = 'G' + index;
    const entry = report.generations[index];
    assert.equal(entry.generation, generation);
    assert.equal(entry.compilerDigest, report.generations[index - 1].artifactDigest);
    assert.equal(entry.inputDigest, report.inputDigest);
    const out = join(output, generation);
    assert.notEqual(entry.artifactDigest, report.generations[0].artifactDigest, 'Seed artifact substituted');
    if (index === 1) {
        const delivery = readSeedDelivery(out, entry.artifact);
        assert.equal(delivery.deliveryDigest, entry.deliveryDigest, 'G1 delivery changed');
        assert.equal(delivery.artifactDigest, entry.artifactDigest, 'G1 artifact changed');
        return delivery;
    }
    const {file} = contained(out, entry.artifact, '.node');
    assert.equal(hash(file), entry.artifactDigest);
    const input = join(output, generation + '-input');
    verifyInput(input);
    const delivery = readVDelivery(out);
    assert.equal(delivery.file, file);
    assert.equal(delivery.evidenceDigest, entry.evidenceDigest, 'Semantic receipt changed after build');
    const graph = verifyBootstrapPackageGraph(delivery.request, input, projectIn(input), frozen, members);
    assert.equal(digest(JSON.stringify(graph)), entry.graphDigest, 'Package graph changed after build');
    return {...delivery, out, graph};
}

// Runtime arguments and two simultaneous environments distinguish a callable
// from a code pointer, a borrowed stack address, or a single global cell.
const closureFixture = `namespace sample;
using std.primitive;
using std.collection.{ArrayList,ArrayView};
[export] micro window(x:i64,y:i64)->i64 {
    let mut list:ArrayList<i64> = ArrayList::new(1)
    list.push(x)
    let old:ArrayView<i64> = list.view()
    list.push(y)
    list⁅0⁆ = y
    return old⁅0⁆
}
[export] micro copy(x:i64,y:i64)->i64 {
    let mut list:ArrayList<i64> = ArrayList::new(1)
    list.push(x)
    let snapshot:[i64] = list.to_array()
    list⁅0⁆ = y
    return snapshot⁅0⁆
}
[export] micro failText(message:utf8)->i64 {
    std::types::panic(message)
    return 1_i64
}
[export] micro byteIndex(text:utf8, index:i64)->i64 { return text.byte_at(index as usize) as i64 }
[export] micro literal()->i64 { let msg:utf8 = "测试🧭" return msg.byte_length() as i64 }
micro make(value:i64) -> micro(i64) -> i64 {
    return micro(other:i64) -> i64 { return value }
}
micro apply(f:micro(i64)->i64, x:i64)->i64 { return f(x) }
[export] micro retained(x:i64,y:i64)->i64 {
    let f = make(x)
    let g = make(y)
    return apply(f,g(x))
}
[export] micro shared(x:i64,y:i64)->i64 {
    let mut a:i64 = x
    let read = micro()->i64 { return a }
    let set = micro(v:i64)->i64 { a = v; return a }
    set(y)
    return read()
}
[export] micro nested(x:i64,y:i64)->i64 {
    let f = micro()->i64 { let g = micro()->i64 { return x }; return g() }
    return f()
}
class Cell { value:i64 }
class Pair { first:Cell, read:micro(i64)->i64, second:Cell }
micro create(v:i64)->Cell { return Cell { value:v } }
micro write(mut cell:Cell,v:i64)->i64 { cell.value=v; return cell.value }
micro forward(mut cell:Cell,v:i64)->i64 { return write(cell,v) }
micro keep(cell:Cell)->micro(i64)->i64 { return micro(ignored:i64)->i64 { return cell.value } }
micro pair(x:i64,y:i64)->Pair {
    let left:Cell=create(x)
    return Pair { second:create(y), read:keep(left), first:left }
}
[export] micro aliasing(x:i64,y:i64)->i64 {
    let mut p:Pair=pair(x,y)
    let saved=p.read
    forward(p.first,y)
    p.first=create(x)
    return saved(x)
}
[export] micro separate(x:i64,y:i64)->i64 {
    let mut p:Pair=pair(x,y)
    p.first.value=y
    p.second=create(x)
    return p.second.value
}
`;

function executeFixture() {
    const assert = require('node:assert/strict');
    const a = require(process.argv[1]);
    const text = 'X🧭中' + String.fromCharCode(0) + 'Y';
    const bytes = Buffer.from(text);
    assert.throws(() => a.failText(text), error => error.message === text);
    assert.throws(() => a.byteIndex(text, BigInt(bytes.length)), /Utf8Text byte_at/);
    for (const [i, byte] of bytes.entries()) assert.equal(a.byteIndex(text, BigInt(i)), BigInt(byte));
    assert.equal(a.literal(), 10n);
    for (const x of [-110n, 0n, 7n, 12001n]) {
        assert.equal(a.pickNumber(x), x + 35n);
        for (const y of [-(1n << 63n), 0n, 13n, (1n << 63n) - 1n]) {
            assert.equal(a.retained(x, y), x);
            assert.equal(a.shared(x, y), y);
            assert.equal(a.nested(x, y), x);
            assert.equal(a.aliasing(x, y), y);
            assert.equal(a.separate(x, y), x);
            assert.equal(a.window(x, y), x);
            assert.equal(a.copy(x, y), x);
        }
    }
}

function verify(g2, g3, members) {
    gates.artifact_generation = true;
    verifyInput(snapshot);
    gates.provenance = true;
    for (const [name, item] of [['G2', g2], ['G3', g3]]) {
        const fixtureInput = inputFor(name + '-fixture');
        const fixture = writeNodeArithmeticFixture(join(fixtureInput, 'fixture'), target);
        writeFileSync(join(fixture.app, 'source', 'closures.v'), closureFixture, {flag: 'wx'});
        const fixtureManifest = snapshotManifest(fixtureInput);
        const fixtureDigest = digest(JSON.stringify(fixtureManifest));
        if (name === 'G2') {
            report.fixtureInputDigest = fixtureDigest;
            writeFileSync(join(output, 'frozen-fixture.json'), JSON.stringify(fixtureManifest, null, 2) + '\n');
        }
        assert.equal(fixtureDigest, report.fixtureInputDigest, 'Fixture inputs differ');
        const fixtureOut = join(output, name + '-fixture');
        mkdirSync(fixtureOut);
        run(['-e', buildProgram, item.file, fixture.app, fixtureOut, target, '{}'], name + ': load and build a two-package fixture');
        assert.equal(digest(JSON.stringify(snapshotManifest(fixtureInput))), report.fixtureInputDigest, 'Fixture input changed');
        const fixtureDelivery = readVDelivery(fixtureOut, {});
        verifyBootstrapPackageGraph(fixtureDelivery.request, fixtureInput, fixture.app, new Map(fixtureManifest),
            new Map([...members, ['sample', 'fixture/app'], ['math', 'fixture/lib']]));
        run(['-e', '(' + executeFixture.toString() + ')()', fixtureDelivery.file], name + ': execute fixture output');
        assert.equal(hash(item.file), item.artifactDigest, 'Compiler changed while building the fixture');
        assert.equal(hash(fixtureDelivery.file), fixtureDelivery.artifactDigest, 'Fixture changed during execution');
    }
    gates.execution = true;
    save('Compare G2 and G3 semantic evidence');
    for (const [index, item] of [[2, g2], [3, g3]]) {
        const {evidence} = item;
        const loadedNames = evidence.exports.map(([name]) => name);
        run(['-e', 'const a=require(process.argv[1]); const names=JSON.parse(process.argv[2]); if(JSON.stringify(Object.keys(a).sort())!==JSON.stringify(names)||names.some(n=>typeof a[n]!=="function")) process.exitCode=1;', item.file, JSON.stringify(loadedNames.sort())], 'G' + index + ': verify loaded export surface');
        report.generations[index].semanticDigest = digest(JSON.stringify([
            item.graph, evidence.exports, evidence.bindings, evidence.functions,
        ]));
    }
    gates.loadability = true;
    gates.semantic_stability = report.generations[2].semanticDigest === report.generations[3].semanticDigest;
    assert.ok(gates.semantic_stability, 'G2 and G3 semantic evidence differs');
    report.success = true;
    save('Complete');
}

let processIndex = 0;
try {
    if (stage === 'G1') buildFirst();
    else {
        const files = verifyInput(snapshot);
        assert.deepEqual(read(join(output, report.inputManifest)), {
            format: 'valkyrie.bootstrap-input/v0', target, hostAbi, inputDigest: report.inputDigest, files,
        }, 'Manifest does not match the actual frozen workspace');
        verifyWorkspaceCheck(readFileSync(join(output, 'G0-report.json')), report, files);
        const frozen = new Map(files);
        const members = checkedMembers(readFileSync(join(output, 'members.json')), report.membersDigest);
        const chain = Array.from({length: expected}, (_, i) => previous(i + 1, frozen, members));
        if (stage === 'verify') verify(chain[1], chain[2], members);
        else buildWith(chain.at(-1), stage, frozen, members);
    }
    if (stage !== 'verify') save(stage + ': complete');
    const stageReceipt = join(output, stage + '-report.json');
    cpSync(reportPath, stageReceipt, {force: false, errorOnExist: true});
    console.log(stage + ' receipt SHA-256: ' + hash(stageReceipt));
} catch (error) {
    report.error = error.message;
    save(report.phase);
    console.error(error.message);
    process.exitCode = 1;
}
