import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdirSync, mkdtempSync, readdirSync, readFileSync, writeFileSync} from 'node:fs';
import {basename, join} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {pinSeedWorkspace} from '../g0-check/workspace.mjs';

const script = fileURLToPath(new URL('../bootstrap-g0-g3.mjs', import.meta.url));
const cache = fileURLToPath(new URL('../../.cache/bootstrap/', import.meta.url));
const hash = bytes => createHash('sha256').update(bytes).digest('hex');

test('the checker rejects replacement libraries and member paths outside the snapshot', () => {
    const check = fileURLToPath(new URL('../g0-check/check.mjs', import.meta.url));
    for (const flag of ['--host-sdk-rev', '--host-sdk-snapshot', '--host-sdk-sha256']) {
        const result = spawnSync(process.execPath, [check, flag, 'external'], {encoding: 'utf8'});
        assert.equal(result.status, 1);
        assert.match(result.stderr, /ERR_PARSE_ARGS_UNKNOWN_OPTION/);
    }
    const members = {'legion.node': 'projects/node', std: 'projects/std', 'std.adaptor.windows': 'projects/windows'};
    const files = new Set(Object.values(members).map(path => 'input/' + path + '/legion.von'));
    for (const path of ['../sdk/std', 'projects/../../std', 'projects/other', 'C:/std']) {
        assert.throws(() => pinSeedWorkspace(cache, {...members, std: path}, files), /Unfrozen workspace member/);
    }
});

test('G2 checks the original G0 and the files behind the G1 delivery before invoking a compiler', () => {
    mkdirSync(cache, {recursive: true});
    const run = mkdtempSync(join(cache, 'test-chain-'));
    const input = join(run, 'input');
    const g1 = join(run, 'G1');
    mkdirSync(input);
    mkdirSync(g1);
    writeFileSync(join(input, 'legions.von'), 'source');
    const files = [['legions.von', hash('source')]];
    const inputDigest = hash(JSON.stringify(files));
    const target = 'x86_64-pc-windows-msvc', hostAbi = 'node-api';
    const manifest = JSON.stringify({format: 'valkyrie.bootstrap-input/v0', target, hostAbi, inputDigest, files});
    writeFileSync(join(run, 'frozen-input.json'), manifest);
    const members = JSON.stringify({'legion.node': 'projects/legion.node'});
    writeFileSync(join(run, 'members.json'), members);
    const checked = {kind: 'valkyrie.g0-source-check/v0', phase: 'checked', success: true,
        seed: hash('seed'), revision: 'a'.repeat(40), lockDigest: hash('lock'), checker: hash('checker'),
        membersDigest: hash(members), seedConfigDigest: hash('pins'), sourceFiles: {workspace: 1},
        providers: 1, providerSources: {workspace: 1}, inputDigest: hash(JSON.stringify([['input/legions.von', hash('source')]]))};
    const artifact = 'compiler.node';
    const entries = [artifact, 'run-contracts.txt', 'compile-evidence.txt'].map(name => {
        writeFileSync(join(g1, name), name);
        return {name, sha256: hash(name)};
    });
    const delivery = JSON.stringify({schema_version: 1, files: entries});
    writeFileSync(join(g1, '.nyar-delivery.json'), delivery);
    function reject(check, reason) {
        const bytes = JSON.stringify(check);
        writeFileSync(join(run, 'G0-report.json'), bytes);
        const receipt = JSON.stringify({kind: 'valkyrie.bootstrap.g0-g3/v0', phase: 'G1: complete', success: false,
            target, hostAbi, inputDigest, inputManifest: 'frozen-input.json', manifestDigest: hash(manifest),
            sourceCheck: hash(bytes), checkedInputDigest: checked.inputDigest, membersDigest: checked.membersDigest,
            seedConfigDigest: checked.seedConfigDigest, generations: [
                {generation: 'G0', identity: checked.revision, artifactDigest: checked.seed},
                {generation: 'G1', artifact, artifactDigest: hash(artifact), compilerDigest: checked.seed,
                    inputDigest, deliveryDigest: hash(delivery)},
            ]});
        writeFileSync(join(run, 'G1-report.json'), receipt);
        writeFileSync(join(run, 'g0-g3-report.json'), receipt);
        const result = spawnSync(process.execPath, [script, 'G2', basename(run), '--previous-sha256', hash(receipt)], {encoding: 'utf8'});
        assert.equal(result.status, 1);
        assert.match(result.stderr, reason);
        assert.ok(!readdirSync(run).some(name => name.startsWith('G2') || name.startsWith('process-')));
    }
    reject({...checked, hostSdk: {digest: hash('external')}}, /workspace-only G0 check/);
    reject({...checked, providerSources: {workspace: 0, hostSdk: 1}}, /hostSdk/);
    writeFileSync(join(run, 'members.json'), '{}');
    reject(checked, /Checked workspace members changed/);
    writeFileSync(join(run, 'members.json'), members);
    for (const {name} of entries) {
        writeFileSync(join(g1, name), 'replaced');
        reject(checked, new RegExp('G1 delivery file changed: ' + name));
        writeFileSync(join(g1, name), name);
    }
});

test('G3 rejects a spliced G1 even when both latest copies and their digest agree', () => {
    mkdirSync(cache, {recursive: true});
    const run = mkdtempSync(join(cache, 'test-chain-'));
    const g1 = {kind: 'valkyrie.bootstrap.g0-g3/v0', phase: 'G1: complete', success: false,
        target: 'x86_64-pc-windows-msvc', hostAbi: 'node-api', membersDigest: hash('members'),
        generations: [{generation: 'G0'}, {generation: 'G1', artifactDigest: hash('first')}]};
    const g2 = {...g1, phase: 'G2: complete', previousDigest: hash(JSON.stringify(g1)),
        generations: [...g1.generations, {generation: 'G2'}]};
    function reject(prior, current, reason) {
        const bytes = JSON.stringify(current);
        writeFileSync(join(run, 'G1-report.json'), JSON.stringify(prior));
        writeFileSync(join(run, 'G2-report.json'), bytes);
        writeFileSync(join(run, 'g0-g3-report.json'), bytes);
        const result = spawnSync(process.execPath, [script, 'G3', basename(run), '--previous-sha256', hash(bytes)], {encoding: 'utf8'});
        assert.equal(result.status, 1);
        assert.match(result.stderr, reason);
        assert.equal(readFileSync(join(run, 'g0-g3-report.json'), 'utf8'), bytes);
    }
    reject({...g1, target: 'other'}, g2, /Prior stage receipt changed/);
    reject(g1, {...g2, generations: [g1.generations[0], {generation: 'G1'}, g2.generations[2]]}, /Generation history changed/);
    reject(g1, {...g2, languageOptions: {specialization_budget: '5'}}, /Bootstrap policy or inputs changed/);
    reject(g1, {...g2, hostSdk: {digest: hash('external')}}, /workspace-only bootstrap history/);
});

test('G2 rejects missing provenance before staging inputs or loading an addon', () => {
    mkdirSync(cache, {recursive: true});
    const run = mkdtempSync(join(cache, 'test-chain-'));
    const report = join(run, 'g0-g3-report.json');
    const receipt = JSON.stringify({kind: 'valkyrie.bootstrap.g0-g3/v0', phase: 'G1: build compiler'});
    writeFileSync(report, receipt);
    function reject(args, reason) {
        const result = spawnSync(process.execPath, [script, 'G2', basename(run), ...args], {encoding: 'utf8'});
        assert.equal(result.status, 1);
        assert.match(result.stderr, reason);
        assert.equal(readFileSync(report, 'utf8'), receipt);
        assert.deepEqual(readdirSync(run), ['g0-g3-report.json']);
    }
    reject(['--previous-sha256', hash(receipt)], /Predecessor is incomplete/);
    reject(['--previous-sha256', hash(receipt + ' ')], /Predecessor receipt changed/);
    reject(['--previous-sha256', hash(receipt), '--seed', 'extra.node'], /Expected predecessor receipt hash only/);
    for (const flag of ['--specialization-budget', '--type-application-budget']) {
        reject(['--previous-sha256', hash(receipt), flag, '8192'], /Expected predecessor receipt hash only/);
    }
});
