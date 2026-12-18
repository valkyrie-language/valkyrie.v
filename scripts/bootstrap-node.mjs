#!/usr/bin/env node

// Exercise the source build through the installed Rust seed. A successful
// probe produces a G1 candidate; execution and isolated self-compilation are
// separate acceptance steps.
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdirSync, mkdtempSync, readFileSync, writeFileSync} from 'node:fs';
import {dirname, join, resolve} from 'node:path';
import {createRequire} from 'node:module';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {parseArgs} from 'node:util';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const project = join(root, 'projects', 'legion._', 'projects', 'legion.tools');
const target = 'wasm-node';
// Intentional workspace dependencies for a source-produced compiler. A plan
// that silently selects no profile for one of these is not a source closure.
const requiredGroups = [
    'legion.tools', 'std', 'std.adaptor.wasm', 'nyar', 'nyar.language',
    'nyar.analyzer', 'nyar.optimizer', 'nyar.package_manager', 'nyar.package_registry',
    'std.data.text.valkyrie', 'std.data.text.von',
];
const {values} = parseArgs({options: {legion: {type: 'string'}, output: {type: 'string'}, help: {type: 'boolean'}}});
if (values.help) {
    console.log('Usage: node scripts/bootstrap-node.mjs --legion <installed legion.mjs> [--output <directory>]');
    process.exit(0);
}
if (!values.legion) throw new Error('Pass the installed seed entry with --legion');

const seed = resolve(values.legion);
const output = resolve(values.output ?? join(root, 'dist', 'bootstrap-node'));
mkdirSync(output, {recursive: true});
const runDir = mkdtempSync(join(output, 'source-probe-'));
const delivery = join(runDir, 'g1');
const reportPath = join(runDir, 'source-probe.json');
const revision = spawnSync('git', ['rev-parse', 'HEAD'], {cwd: root, encoding: 'utf8'});
const sourceStatus = spawnSync('git', ['status', '--porcelain', '--untracked-files=normal'], {cwd: root, encoding: 'utf8'});
const report = {
    kind: 'legion.node-source-probe/v0',
    sourceRevision: revision.status === 0 ? revision.stdout.trim() : null,
    sourceTreeClean: sourceStatus.status === 0 && sourceStatus.stdout.trim() === '',
    node: process.version,
    seed,
    project,
    target,
    steps: {},
    candidateBuilt: false,
};

function run(stage, args) {
    const result = spawnSync(process.execPath, [seed, ...args], {
        cwd: root,
        encoding: 'utf8',
        timeout: 300_000,
        maxBuffer: 16 * 1024 * 1024,
    });
    const stdout = result.stdout ?? '';
    const stderr = result.stderr ?? '';
    writeFileSync(join(runDir, stage + '.stdout.log'), stdout);
    writeFileSync(join(runDir, stage + '.stderr.log'), stderr);
    report.steps[stage] = {status: result.status, signal: result.signal, error: result.error?.message};
    process.stdout.write(stdout);
    process.stderr.write(stderr);
    if (result.status !== 0 || result.error) throw new Error(stage + ' failed: ' + (result.error?.message ?? (stderr.trim() || 'exit ' + result.status)));
}

try {
    report.seedEntrySha256 = createHash('sha256').update(readFileSync(seed)).digest('hex');
    run('seed-version', ['version']);
    if (process.env.VALKYRIE_NATIVE) throw new Error('Use the installed seed without VALKYRIE_NATIVE');
    const require = createRequire(seed);
    const api = await import(pathToFileURL(require.resolve('@nyar/valkyrie/legion')).href);
    const addon = api.legionNativePath();
    if (!addon) throw new Error('The installed seed has no native addon for this host');
    report.seedAddonSha256 = createHash('sha256').update(readFileSync(addon)).digest('hex');
    report.compilerBuildIdentity = api.legionCompilerBuildIdentity();
    if (!/^[a-f0-9]{40}$/.test(report.compilerBuildIdentity)) throw new Error('Seed compiler identity is not an exact revision');

    const plan = api.legionPlanProject(project, target);
    writeFileSync(join(runDir, 'plan.json'), JSON.stringify(plan, null, 2) + '\n');
    if (!plan.ok) throw new Error('plan failed: ' + plan.error);
    if (plan.target !== api.NODE_WASM_TARGET) throw new Error('Probe planned an unexpected target: ' + plan.target);
    const plannedKeys = new Set(plan.groups.filter(group => group.fileCount > 0).map(group => group.dependencyKey));
    const missing = requiredGroups.filter(key => !plannedKeys.has(key));
    if (missing.length) throw new Error('Plan excluded required source groups: ' + missing.join(', '));
    report.steps.plan = {status: 0, groups: plan.groups, sourceFileCount: plan.sourceCount};
    console.log('Plan: ' + plan.semanticGroupCount + ' groups, ' + plan.sourceCount + ' sources');

    run('build', ['build', project, '--target', target, '--output', delivery]);
    const manifest = readFileSync(join(delivery, 'run-contracts.txt'));
    const contract = api.readExecutionManifest(delivery);
    const fresh = api.isArtifactCacheFresh(delivery, api.NODE_WASM_TARGET, project);
    if (!fresh.fresh || contract?.artifact_kind !== 'binary' || contract.compiler_build_identity !== report.compilerBuildIdentity) {
        throw new Error('G1 execution manifest rejected: ' + (fresh.reason ?? 'missing binary or compiler identity'));
    }
    report.manifestSha256 = createHash('sha256').update(manifest).digest('hex');
    report.candidateBuilt = true;
} catch (error) {
    report.error = error.message;
    console.error(report.error);
    process.exitCode = 1;
} finally {
    writeFileSync(reportPath, JSON.stringify(report, null, 2) + '\n');
    console.log('Source probe report: ' + reportPath);
}
