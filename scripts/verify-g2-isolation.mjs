#!/usr/bin/env node

// Isolated G2 cold build: the G1 native extension must rebuild its own
// project without the Rust seed, without old addons and without caches.
// Usage: node scripts/verify-g2-isolation.mjs <g1.addon> <legion-cli.mjs> [sourceRoot]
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
const [g1Path, cliPathArg, sourceRootArg] = process.argv.slice(2);
const cliPath = cliPathArg ?? process.env.LEGION_CLI ?? '';
if (!g1Path || !cliPath) {
    throw new Error('Usage: node verify-g2-isolation.mjs <g1.addon> <legion-cli.mjs> [sourceRoot]');
}
assert.ok(existsSync(resolve(cliPath)), 'legion CLI entry missing: ' + cliPath);
const sourceRoot = resolve(sourceRootArg ?? repoRoot);
const project = join(sourceRoot, 'projects', 'legion._', 'projects', 'legion.node');
assert.ok(existsSync(project), 'legion.node project missing under ' + sourceRoot);
const require = createRequire(import.meta.url);
const g1 = require(resolve(g1Path));
assert.ok(g1.buildProject instanceof Function, 'G1 addon must expose buildProject');
const hash = file => createHash('sha256').update(readFileSync(file)).digest('hex');
const g1Hash = hash(resolve(g1Path));
console.log('G1 addon sha256:', g1Hash);

// 独立进程环境：只保留运行 Node 所需的系统变量，去掉所有 seed/loader/cache 线索。
const ENV_WHITELIST = [
    'PATH', 'Path', 'SystemRoot', 'SYSTEMROOT', 'windir', 'ComSpec', 'PATHEXT',
    'TEMP', 'TMP', 'TMPDIR', 'HOME', 'USERPROFILE', 'APPDATA', 'LOCALAPPDATA',
    'NUMBER_OF_PROCESSORS', 'PROCESSOR_ARCHITECTURE', 'OS', 'LANG', 'LC_ALL',
];
const cleanEnv = {};
for (const key of ENV_WHITELIST) {
    if (process.env[key] !== undefined) cleanEnv[key] = process.env[key];
}
const inheritedLeaks = Object.keys(process.env).filter(key => /VALKYRIE|LEGION|NYAR|SEED|G0|RUST/i.test(key));
if (inheritedLeaks.length > 0) {
    console.log('ignored seed-related environment variables:', inheritedLeaks.join(', '));
}

const runDir = mkdtempSync(join(tmpdir(), 'legion-g2-'));
// 把宿主目录与临时目录重定向到本次隔离运行目录，避免接触开发缓存或旧种子产物。
for (const key of ['HOME', 'USERPROFILE', 'TEMP', 'TMP', 'TMPDIR', 'APPDATA', 'LOCALAPPDATA']) {
    cleanEnv[key] = runDir;
}
const processRecord = join(runDir, 'g2-build-process.txt');
const program = 'const a=require(process.argv[1]);' +
    'console.log("loaded_addon="+require.resolve(process.argv[1]));' +
    'const rc=a.buildProject(process.argv[2],"node",process.argv[3],false);' +
    'console.log("g2 buildProject rc="+rc.toString());' +
    'process.exit(rc===0n?0:1);';
const built = spawnSync(process.execPath, ['-e', program, resolve(g1Path), project, runDir], {
    cwd: runDir, env: cleanEnv, encoding: 'utf8', timeout: 30 * 60 * 1000, maxBuffer: 32 * 1024 * 1024,
});
process.stdout.write(built.stdout ?? '');
process.stderr.write(built.stderr ?? '');
assert.equal(built.status, 0, 'G2 cold build failed inside the isolated G1 candidate');
assert.ok((built.stdout ?? '').includes('loaded_addon=' + resolve(g1Path)), 'isolated build must load only the given G1 addon');

function field(file, name) {
    if (!existsSync(file)) return '';
    const lines = readFileSync(file, 'utf8').split(/\r?\n/);
    const matches = lines.filter(line => line.startsWith(name + ': '));
    return matches.length === 1 ? matches[0].slice(name.length + 2) : '';
}

// 按本次构建回执与交付清单定位制品，不在输出根目录盲找。
function findG2Artifact(root, target) {
    const targetDir = join(root, target);
    const resultFile = join(targetDir, 'backend-result.txt');
    const artifactFromResult = field(resultFile, 'artifact_path');
    if (artifactFromResult && existsSync(artifactFromResult)) return artifactFromResult;
    const deliveryFile = join(targetDir, '.nyar-delivery.json');
    if (existsSync(deliveryFile)) {
        try {
            const delivery = JSON.parse(readFileSync(deliveryFile, 'utf8'));
            const candidate = delivery.artifact ?? delivery.artifact_path ?? delivery.product?.artifact_path;
            if (typeof candidate === 'string' && existsSync(candidate)) return candidate;
        } catch {
            // 回执解析失败时继续使用目录扫描兜底，但只认目标子目录。
        }
    }
    const files = readdirSync(targetDir).filter(name => name.endsWith('.node'));
    assert.equal(files.length, 1, 'expected exactly one .node artifact under ' + targetDir);
    return join(targetDir, files[0]);
}

const target = 'x86_64-pc-windows-msvc';
const g2Path = findG2Artifact(runDir, target);
assert.ok(existsSync(g2Path), 'G2 artifact missing from the delivery manifest or backend result');
const g2Hash = hash(g2Path);
console.log('G2 addon sha256:', g2Hash);
if (g2Hash === g1Hash) {
    // 相同字节可能是确定性构建的合法结果，只记录，不作为失败依据；来源由本次构建回执独立证明。
    console.log('G2 artifact bytes are identical to G1; provenance is verified from the build result record.');
}
const resultFile = join(runDir, target, 'backend-result.txt');
assert.equal(field(resultFile, 'success'), 'true', 'G2 build must record a successful backend result');
assert.equal(field(resultFile, 'artifact_sha256'), g2Hash, 'G2 build result digest must match the delivered artifact');
assert.equal(resolve(field(resultFile, 'artifact_path')), resolve(g2Path), 'G2 artifact path must match the build result record');
// 正式资源装配：交付目录 locale 资源包格式正确，且同一资源包标识已嵌入 G2 制品。
const localeBundlePath = join(runDir, 'locale.bundle');
if (existsSync(localeBundlePath)) {
    const bundleBytes = readFileSync(localeBundlePath);
    assert.ok(bundleBytes.length >= 20 && bundleBytes.subarray(0, 8).toString('latin1') === 'NYARLOC1', 'locale.bundle must start with NYARLOC1 header');
    assert.equal(bundleBytes.readUInt32LE(8), 2, 'locale.bundle must use version 2 entry layout');
    assert.ok(readFileSync(g2Path).includes(Buffer.from('NYARLOC1', 'latin1')), 'G2 artifact must embed the locale resource bundle');
}
const provenance = `isolated build loaded ${resolve(g1Path)} -> ${g2Path}`;
require('node:fs').writeFileSync(processRecord, provenance + '\n');

// G2 模块必须在干净环境里重新加载，并通过 Node API 与安装后 CLI 两条路径分别验收。
const child = spawnSync(process.execPath, [join(here, 'verify-node-child-build.mjs'), g2Path, resolve(cliPath)], {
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
assert.ok(existsSync(g1ContractPath), 'G1 run-contracts.txt missing: ' + g1ContractPath);
assert.ok(existsSync(g2ContractPath), 'G2 run-contracts.txt missing: ' + g2ContractPath);
const same = contract(g1ContractPath) === contract(g2ContractPath);
console.log('run contracts normalized equal:', same);
assert.ok(same, 'G1 and G2 run contracts must converge; missing contracts cannot sign off');
console.log('G2 isolation acceptance passed. Files in delivery:', readdirSync(runDir).join(', '));
console.log('G2 output directory:', runDir);
