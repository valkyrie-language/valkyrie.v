#!/usr/bin/env node

// Isolated G2 cold build: the G1 native extension must rebuild its own
// project without the Rust seed, without old addons and without caches.
// Usage: node scripts/verify-g2-isolation.mjs <g1.addon> [sourceRoot]
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdtempSync, readdirSync, readFileSync, existsSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {tmpdir} from 'node:os';

const here = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(here, '..');
const [g1Path, sourceRootArg] = process.argv.slice(2);
if (!g1Path) throw new Error('Usage: node verify-g2-isolation.mjs <g1.addon> [sourceRoot]');
const sourceRoot = resolve(sourceRootArg ?? repoRoot);
const project = join(sourceRoot, 'projects', 'legion._', 'projects', 'legion.node');
assert.ok(existsSync(project), 'legion.node project missing under ' + sourceRoot);
const require = createRequire(import.meta.url);
const g1 = require(resolve(g1Path));
assert.ok(g1.buildProject instanceof Function, 'G1 addon must expose buildProject');
const hash = file => createHash('sha256').update(readFileSync(file)).digest('hex');
const g1Hash = hash(resolve(g1Path));
console.log('G1 addon sha256:', g1Hash);

// A clean environment removes seed paths, caches and loader hooks.
const cleanEnv = {...process.env};
for (const key of ['NODE_OPTIONS', 'NODE_PATH', 'VALKYRIE_NATIVE']) delete cleanEnv[key];

const runDir = mkdtempSync(join(tmpdir(), 'legion-g2-'));
const program = 'const a=require(process.argv[1]);' +
    'const rc=a.buildProject(process.argv[2],"node",process.argv[3],false);' +
    'console.log("g2 buildProject rc="+rc.toString());' +
    'process.exit(rc===0n?0:1);';
const built = spawnSync(process.execPath, ['-e', program, resolve(g1Path), project, runDir], {
    cwd: runDir, env: cleanEnv, encoding: 'utf8', timeout: 30 * 60 * 1000, maxBuffer: 32 * 1024 * 1024,
});
process.stdout.write(built.stdout ?? '');
process.stderr.write(built.stderr ?? '');
assert.equal(built.status, 0, 'G2 cold build failed inside the isolated G1 candidate');

const g2Path = join(runDir, 'legion.win32-x64-msvc.node');
assert.ok(existsSync(g2Path), 'G2 artifact missing from the delivery directory');
const g2Hash = hash(g2Path);
assert.notEqual(g2Hash, g1Hash, 'G2 must not be a copy of the G1 file');
console.log('G2 addon sha256:', g2Hash);

// The G2 module must load fresh and reproduce the child build contract.
const child = spawnSync(process.execPath, [join(here, 'verify-node-child-build.mjs'), g2Path], {
    cwd: repoRoot, env: cleanEnv, encoding: 'utf8', timeout: 30 * 60 * 1000, maxBuffer: 32 * 1024 * 1024,
});
process.stdout.write(child.stdout ?? '');
process.stderr.write(child.stderr ?? '');
assert.equal(child.status, 0, 'G2 failed the two-package child build acceptance');

// Stage convergence: compare normalized run contracts, not raw bytes.
function contract(file) {
    const text = readFileSync(file, 'utf8');
    return text.split(/\r?\n/)
        .filter(line => !/compiler_build_identity|generation|sha256/.test(line))
        .join('\n');
}
const g1ContractPath = join(dirname(resolve(g1Path)), 'run-contracts.txt');
const g2ContractPath = join(runDir, 'run-contracts.txt');
if (existsSync(g1ContractPath) && existsSync(g2ContractPath)) {
    const same = contract(g1ContractPath) === contract(g2ContractPath);
    console.log('run contracts normalized equal:', same);
    assert.ok(same, 'G1 and G2 run contracts must converge');
} else {
    console.log('run contracts comparison skipped: missing contract files');
}
console.log('G2 isolation acceptance passed. Files in delivery:', readdirSync(runDir).join(', '));
console.log('G2 output directory:', runDir);
