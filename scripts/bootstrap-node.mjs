#!/usr/bin/env node

// Exercise the source build through the installed Rust seed. A successful
// probe produces a G1 candidate; execution and isolated self-compilation are
// separate acceptance steps.
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdirSync, mkdtempSync, readFileSync, writeFileSync} from 'node:fs';
import {dirname, extname, isAbsolute, join, relative, resolve, sep} from 'node:path';
import {createRequire} from 'node:module';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {parseArgs} from 'node:util';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
// Intentional workspace dependencies for a source-produced compiler. A plan
// that silently selects no profile for one of these is not a source closure.
const requiredGroups = [
    'legion.tools', 'std', 'nyar', 'nyar.language.valkyrie',
    'valkyrie.toolchain', 'nyar.emitter', 'nyar.package_manager', 'nyar.package_registry',
    'std.data.text', 'std.data.text.valkyrie', 'std.data.text.von',
];
const {values} = parseArgs({options: {legion: {type: 'string'}, output: {type: 'string'}, target: {type: 'string', default: 'node'}, help: {type: 'boolean'}}});
if (values.help) {
    console.log('Usage: node scripts/bootstrap-node.mjs --legion <installed legion.mjs> [--target node|wasm] [--output <directory>]');
    process.exit(0);
}
if (!values.legion) throw new Error('Pass the installed seed entry with --legion');
const target = values.target;
if (target !== 'node' && target !== 'wasm') throw new Error('Expected --target node or wasm');
const native = target === 'node';
const project = join(root, 'projects', 'legion._', 'projects', native ? 'legion.node' : 'legion.cli');
const nativeSdkByPlatform = new Map([
    ['x86_64-pc-windows-msvc', 'std.adaptor.windows'],
    ['x86_64-unknown-linux-gnu', 'std.adaptor.linux'],
]);

const seed = resolve(values.legion);
const output = resolve(values.output ?? join(root, '.cache', 'bootstrap', 'node'));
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

function run(stage, args, cwd = root, env = process.env) {
    const result = spawnSync(process.execPath, args, {
        cwd,
        env,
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
    run('seed-version', [seed, 'version']);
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
    const sdk = native ? nativeSdkByPlatform.get(plan.target) : 'std.adaptor.wasm';
    if (!sdk || (!native && plan.target !== api.WASM_TARGET)) {
        throw new Error('Probe planned an unexpected platform: ' + plan.target);
    }
    report.platform = plan.target;
    const plannedKeys = new Set(plan.groups.filter(group => group.fileCount > 0).map(group => group.dependencyKey));
    const required = [...requiredGroups, sdk, native ? 'legion.node' : 'legion.cli'];
    // Windows glob matching uses the versioned case tables.
    if (sdk === 'std.adaptor.windows') required.push('unicode.case', 'unicode.types');
    const missing = required.filter(key => !plannedKeys.has(key));
    if (missing.length) throw new Error('Plan excluded required source groups: ' + missing.join(', '));
    report.steps.plan = {status: 0, groups: plan.groups, sourceFileCount: plan.sourceCount};
    console.log('Plan: ' + plan.semanticGroupCount + ' groups, ' + plan.sourceCount + ' sources');

    run('build', [seed, 'build', project, '--target', target, '--output', delivery]);
    const manifest = readFileSync(join(delivery, 'run-contracts.txt'));
    const contract = api.readExecutionManifest(delivery);
    const fresh = api.isArtifactCacheFresh(delivery, plan.target, project);
    if (!fresh.fresh || contract?.artifact_kind !== (native ? 'library' : 'binary') || contract.compiler_build_identity !== report.compilerBuildIdentity) {
        throw new Error('G1 execution manifest rejected: ' + (fresh.reason ?? 'artifact kind or compiler identity mismatch'));
    }
    report.manifestSha256 = createHash('sha256').update(manifest).digest('hex');
    if (native) {
        const entry = contract.library_exports.find(item => item.source_name === 'build_project' && item.logical_name === 'buildProject');
        if (!entry || entry.abi !== 'node-api' || !entry.signature_available ||
            entry.parameters.join(',') !== 'utf8,utf8,utf8,utf8' || entry.returns !== 'i64') {
            throw new Error('G1 is missing the Node-API buildProject export and carrier signature');
        }
        const file = resolve(delivery, entry.physical_artifact);
        const pathInDelivery = relative(delivery, file);
        if (isAbsolute(pathInDelivery) || pathInDelivery === '..' || pathInDelivery.startsWith('..' + sep) || extname(file) !== '.node') {
            throw new Error('G1 export does not reference an addon within its output directory');
        }
        report.candidateAddonSha256 = createHash('sha256').update(readFileSync(file)).digest('hex');
        report.candidateAddonPath = file;
        if (report.candidateAddonSha256 === report.seedAddonSha256) throw new Error('G1 addon is the Rust seed');
        const env = {...process.env};
        delete env.NODE_OPTIONS;
        delete env.NODE_PATH;
        delete env.VALKYRIE_NATIVE;
        run('load-addon', ['-e', 'if (!(require(process.argv[1]).buildProject instanceof Function)) process.exit(1)', file], delivery, env);
    }
    report.candidateBuilt = true;
} catch (error) {
    report.error = error.message;
    console.error(report.error);
    process.exitCode = 1;
} finally {
    writeFileSync(reportPath, JSON.stringify(report, null, 2) + '\n');
    console.log('Source probe report: ' + reportPath);
}
