#!/usr/bin/env node

// Isolated G2 cold build: the G1 native extension must rebuild its own
// project without the Rust seed, without old addons and without caches.
// Usage: node scripts/verify-g2-isolation.mjs <g1.addon> <legion-cli.mjs> [sourceRoot]
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdirSync, mkdtempSync, readdirSync, readFileSync, existsSync, realpathSync, writeFileSync} from 'node:fs';
import {dirname, extname, isAbsolute, join, relative, resolve, sep} from 'node:path';
import {fileURLToPath} from 'node:url';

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

const cache = join(repoRoot, '.cache/bootstrap');
mkdirSync(cache, {recursive: true});
const runDir = mkdtempSync(join(cache, 'legion-g2-'));
const deadline = Date.now() + 60_000;
function remainingBudget() {
    return Math.max(1_000, deadline - Date.now());
}
// 把宿主目录与临时目录重定向到本次隔离运行目录，避免接触开发缓存或旧种子产物。
for (const key of ['HOME', 'USERPROFILE', 'TEMP', 'TMP', 'TMPDIR', 'APPDATA', 'LOCALAPPDATA']) {
    cleanEnv[key] = runDir;
}
const processRecord = join(runDir, 'g2-build-process.txt');
const program = 'const a=require(process.argv[1]);' +
    'if(typeof a.buildProject!=="function") throw new Error("Missing buildProject export");' +
    'console.log("loaded_addon="+require.resolve(process.argv[1]));' +
    'const rc=a.buildProject(process.argv[2],"node",process.argv[3],JSON.stringify({buildHost:"x86_64-pc-windows-msvc",verbose:false}));' +
    'console.log("g2 buildProject rc="+rc.toString());' +
    'process.exit(rc===0n?0:1);';
const built = spawnSync(process.execPath, ['-e', program, resolve(g1Path), project, runDir], {
    cwd: runDir, env: cleanEnv, encoding: 'utf8', timeout: remainingBudget(), maxBuffer: 32 * 1024 * 1024,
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

const target = 'x86_64-pc-windows-msvc';
const targetDir = join(runDir, target);
const resultFile = join(targetDir, 'backend-result.txt');
const reportedArtifact = field(resultFile, 'artifact_path');
assert.ok(isAbsolute(reportedArtifact) && extname(reportedArtifact) === '.node', 'G2 receipt lacks an absolute Node artifact path');
assert.ok(existsSync(reportedArtifact), 'G2 artifact missing from the backend result');
const g2Path = realpathSync(reportedArtifact);
const pathInOutput = relative(realpathSync(targetDir), g2Path);
assert.ok(pathInOutput && !isAbsolute(pathInOutput) && pathInOutput !== '..' && !pathInOutput.startsWith('..' + sep), 'G2 artifact leaves the target output');
const g2Hash = hash(g2Path);
console.log('G2 addon sha256:', g2Hash);
if (g2Hash === g1Hash) {
    // 相同字节可能是确定性构建的合法结果，只记录，不作为失败依据；来源由本次构建回执独立证明。
    console.log('G2 artifact bytes are identical to G1; provenance is verified from the build result record.');
}
assert.equal(field(resultFile, 'success'), 'true', 'G2 build must record a successful backend result');
assert.equal(field(resultFile, 'artifact_sha256'), g2Hash, 'G2 build result digest must match the delivered artifact');
// 正式资源装配：交付目录 locale 资源包格式正确，且同一资源包标识已嵌入 G2 制品。
const localeBundlePath = join(runDir, 'locale.bundle');
if (existsSync(localeBundlePath)) {
    const bundleBytes = readFileSync(localeBundlePath);
    assert.ok(bundleBytes.length >= 20 && bundleBytes.subarray(0, 8).toString('latin1') === 'NYARLOC1', 'locale.bundle must start with NYARLOC1 header');
    assert.equal(bundleBytes.readUInt32LE(8), 2, 'locale.bundle must use version 2 entry layout');
    assert.ok(readFileSync(g2Path).includes(Buffer.from('NYARLOC1', 'latin1')), 'G2 artifact must embed the locale resource bundle');
}
const provenance = `isolated build loaded ${resolve(g1Path)} -> ${g2Path}`;
writeFileSync(processRecord, provenance + '\n');

// G2 模块必须在干净环境里重新加载，并通过 Node API 与安装后 CLI 两条路径分别验收。
const child = spawnSync(process.execPath, [join(here, 'verify-node-child-build.mjs'), g2Path, resolve(cliPath), sourceRoot], {
    cwd: repoRoot, env: cleanEnv, encoding: 'utf8', timeout: remainingBudget(), maxBuffer: 32 * 1024 * 1024,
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
