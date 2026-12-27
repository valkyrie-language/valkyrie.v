// node scripts/g0-check/prepare-host-sdk.mjs <locked projects directory>
// Explicit G0-only migration. Feed the printed snapshot and digest to check.mjs.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {cpSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {sdkManifest} from './host-sdk.mjs';

const source = realpathSync(process.argv[2]);
const cache = fileURLToPath(new URL('../../.cache/bootstrap/', import.meta.url));
const windows = 'std.adaptors._/std.adaptor.windows';
const baseDigest = '8707bf5a9aaf187cc36576eba6e99d1312ac75b576b36f3872d7f2f854d7fc8b';
const migratedDigest = '2f8ecd651b012ca3e9fad0bacca936d271e8533021bec6a672305c5b684d43da';

// Use the same paths as the checker after it stages these two packages.
function digest(projects) {
    const files = ['std', windows].flatMap(path => {
        const dir = join(projects, path);
        const name = path.split('/').at(-1);
        return sdkManifest(dir, dir).map(([file, hash]) => ['sdk/' + name + '/' + file, hash]);
    }).sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0);
    return createHash('sha256').update(JSON.stringify(files)).digest('hex');
}

assert.equal(digest(source), baseDigest, 'Unrecognized base SDK');
mkdirSync(cache, {recursive: true});
const projects = join(mkdtempSync(join(cache, 'host-sdk-')), 'projects');
for (const path of ['std', windows]) cpSync(join(source, path), join(projects, path), {recursive: true});
assert.equal(digest(projects), baseDigest, 'Base SDK changed while copying');
const dir = join(projects, windows, 'source');
const arithmetic = join(dir, 'math/arithmetic.v');
const lines = readFileSync(arithmetic, 'utf8').split('\r\n');
const matches = lines.filter(line => line.startsWith('[host_provider(std::operator::reference_equal)]'));
assert.equal(matches.length, 1);
const index = lines.indexOf(matches[0]);
assert.equal(lines[index + 1], '');
lines.splice(index, 2);
writeFileSync(arithmetic, lines.join('\r\n'));
const provider = readFileSync(new URL('host-sdk/object.v', import.meta.url), 'utf8');
writeFileSync(join(dir, 'object.v'), provider.replaceAll('\r\n', '\n'), {flag: 'wx'});
assert.equal(digest(projects), migratedDigest, 'Unexpected migrated SDK');
console.log(JSON.stringify({'host-sdk-snapshot': projects, 'host-sdk-sha256': migratedDigest}));
