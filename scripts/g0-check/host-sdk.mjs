import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { cpSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join, relative, sep } from 'node:path';

const digest = bytes => createHash('sha256').update(bytes).digest('hex');
const sha = path => digest(readFileSync(path));
export function sdkManifest(output, dir) {
    const rel = file => relative(output, file).split(sep).join('/');
    return readdirSync(dir, { recursive: true, withFileTypes: true }).flatMap(entry => {
        assert(!entry.isSymbolicLink(), 'Snapshot contains a link: ' + entry.name);
        const file = join(entry.parentPath, entry.name);
        return entry.isFile() ? [[rel(file), sha(file)]] : [];
    }).sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0);
}

// The outer checkout is also a workspace. Pin the seed's entire package lookup
// to the nested snapshot; SDK replacements apply only to this invocation.
export function pinSeedWorkspace(output, checker, sdk) {
    const input = join(output, 'input');
    const members = JSON.parse(execFileSync(checker, ['--frozen-members', input], {encoding: 'utf8'}));
    const dependencies = Object.create(null);
    for (const [name, path] of Object.entries(members)) {
        assert.ok(name && path && relative(input, join(input, path)).split(sep).join('/') === path && !path.startsWith('../'));
        dependencies[name] = {source: 'path', path: 'input/' + path};
    }
    Object.assign(dependencies, sdk?.dependencies);
    const config = join(output, '.config/legion');
    mkdirSync(config, {recursive: true});
    const source = JSON.stringify({dependencies}, null, 2) + '\n';
    writeFileSync(join(config, 'legions.von'), source, {flag: 'wx'});
    return {dependencies, digest: digest(source)};
}

export function selectHostSdk(root, output, args) {
    const sdkRev = args['host-sdk-rev'];
    const snapshot = args['host-sdk-snapshot'];
    assert(!(sdkRev !== undefined && snapshot !== undefined), 'Choose one host SDK source');
    assert.equal(snapshot === undefined, args['host-sdk-sha256'] === undefined, 'Snapshot and SHA-256 must be supplied together');
    const write = (file, data) => writeFileSync(join(output, file), JSON.stringify(data, null, 2) + '\n');
    const git = (...args) => execFileSync('git', ['-C', root, ...args], { maxBuffer: 64 * 1024 ** 2 });
    const rel = file => relative(output, file).split(sep).join('/');
    if (sdkRev === undefined && snapshot === undefined) return null;
    if (sdkRev !== undefined) {
        assert.match(sdkRev, /^[0-9a-f]{40}$/);
        assert.equal(git('rev-parse', sdkRev + '^{commit}').toString().trim(), sdkRev);
    }
    const sdk = join(output, 'sdk');
    const trees = {}, dependencies = {};
    for (const [name, path] of [['std', 'std'], ['std.adaptor.windows', 'std.adaptors._/std.adaptor.windows']]) {
        const dest = join(sdk, name);
        if (snapshot !== undefined) {
            mkdirSync(sdk, { recursive: true });
            // Node v22.23 无 filter 的原生 cpSync 快路径在部分快照目录上会 0xC0000409 fail-fast；
            // 显式 filter 走稳定 JS 递归实现，并保持真实目录普通文件逐项复制语义。
            cpSync(join(snapshot, path), dest, { recursive: true, filter: () => true });
        } else {
            const tree = git('rev-parse', sdkRev + ':projects/' + path).toString().trim();
            mkdirSync(dest, { recursive: true });
            execFileSync('tar', ['-xf', '-', '-C', dest], { input: git('archive', '--format=tar', tree) });
            trees[name] = tree;
        }
        dependencies[name] = { source: 'path', path: rel(dest) };
    }
    const files = sdkManifest(output, sdk);
    write('host-sdk.json', files);
    const hash = digest(JSON.stringify(files));
    if (snapshot !== undefined) assert.equal(hash, args['host-sdk-sha256'], 'Host SDK digest mismatch');
    return { revision: sdkRev, snapshot, trees, dependencies, digest: hash };
}
