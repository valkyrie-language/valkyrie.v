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
const migratedDigest = '6786d9f236037ef1feedc4c5bc3e34195082b24954cd4e74588f088e6f3a493a';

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
for (const path of ['std', windows]) {
    cpSync(join(source, path), join(projects, path), {
        recursive: true,
        filter: file => file !== join(source, windows, 'source/text/Utf8Case.v'),
    });
}
assert.equal(digest(source), baseDigest, 'Base SDK changed while copying');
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
// Move the locked seed SDK to the same UTF boundary. Only the two reviewed
// methods are imported; the final digest covers both and all other SDK files.
const sourceText = readFileSync(new URL('../../projects/std/source/text/Utf8Text.v', import.meta.url), 'utf8').replaceAll('\r\n', '\n');
function method(signature, closing) {
    const start = sourceText.indexOf(signature);
    const end = sourceText.indexOf(closing, start);
    assert(start >= 0 && end > start);
    return sourceText.slice(start, end + closing.length);
}
function migrate(file, transform) {
    const before = readFileSync(file, 'utf8').replaceAll('\r\n', '\n');
    const after = transform(before);
    assert.notEqual(after, before, file);
    writeFileSync(file, after);
}
migrate(join(projects, 'std/legion.von'), s => s.replace('{ "unicode.types": "workspace" }', '{}'));
migrate(join(projects, 'std/source/text/Utf8Text.v'), s => s
    .replace('using std.text;', 'using std.text;\n\n' + method('micro is_text_whitespace(', '\n}'))
    .replace(/    # Unicode 默认全映射[\s\S]*?    micro to_upper\(self\) -> utf8/, method('    micro to_ascii_lowercase(', '\n    }'))
    .replace(/    # Unicode .White_Space. 判定[\s\S]*?\n    }\n\n/, '')
    .replaceAll(/self\.is_whitespace_code_point\(self\.character_at_byte\((\w+)\)\)/g, 'is_text_whitespace(self.character_at_byte($1) as u32)'));
migrate(join(dir, 'io/fs.v'), s => s
    .replace('using std.adaptor.windows.io;', 'using std.adaptor.windows.io;\nusing unicode.case::{text_to_lower};')
    .replace('pattern.to_lower()', 'text_to_lower(pattern)')
    .replace('name.to_lower()', 'text_to_lower(name)'));
assert.equal(digest(projects), migratedDigest, 'Unexpected migrated SDK');
console.log(JSON.stringify({'host-sdk-snapshot': projects, 'host-sdk-sha256': migratedDigest}));
