import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdirSync, mkdtempSync, readdirSync, readFileSync, writeFileSync} from 'node:fs';
import {basename, join} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';

const script = fileURLToPath(new URL('../bootstrap-g0-g3.mjs', import.meta.url));
const cache = fileURLToPath(new URL('../../.cache/bootstrap/', import.meta.url));
const hash = bytes => createHash('sha256').update(bytes).digest('hex');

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
