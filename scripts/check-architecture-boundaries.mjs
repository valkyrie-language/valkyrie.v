#!/usr/bin/env node

// Architecture boundary gate for the revoked `nyar.language.native` package.
// It enforces three independent facts:
//   1. the obsolete language×native package no longer exists;
//   2. language packages never depend on emitter/x64/PE or machine concepts;
//   3. emitter packages never depend on Valkyrie or its private IR.
import {existsSync, readdirSync, readFileSync, statSync} from 'node:fs';
import {dirname, join, relative, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const projectsRoot = join(repoRoot, 'projects');
const nyarRoot = join(projectsRoot, 'nyar._', 'projects');
const failures = [];

function fail(message) {
    failures.push(message);
}

function walk(root, predicate, out = []) {
    if (!existsSync(root)) return out;
    for (const entry of readdirSync(root)) {
        const path = join(root, entry);
        const stat = statSync(path);
        if (stat.isDirectory()) walk(path, predicate, out);
        else if (predicate(path)) out.push(path);
    }
    return out;
}

const obsolete = join(nyarRoot, 'nyar.language.native');
if (existsSync(obsolete)) {
    fail(`撤销包仍存在: ${relative(repoRoot, obsolete)}`);
}

for (const name of ['nyar.language', 'nyar.language.native', 'nyar.language.wasm', 'nyar.language.jvm', 'nyar.language.clr']) {
    if (existsSync(join(nyarRoot, name))) {
        fail(`禁止存在旧语言包或语言×目标同构包: ${name}`);
    }
}
const valkyrieRoot = join(nyarRoot, 'nyar.language.valkyrie');
if (!existsSync(valkyrieRoot)) {
    fail('缺少具体语言包 nyar.language.valkyrie');
}
for (const obsoletePath of ['source/valkyrie', 'source/bash', 'source/bat', 'source/powershell']) {
    if (existsSync(join(valkyrieRoot, obsoletePath))) {
        fail(`语言包遗留重复层级或空占位: ${obsoletePath}`);
    }
}
if (existsSync(join(nyarRoot, 'nyar.emitter', 'source', 'native', 'lir'))) {
    fail('禁止恢复 native/lir 目录，目标表示按职责归入 machine/builder/x64 等模块');
}
for (const forbiddenPackage of ['nyar.lir', 'nyar.llir']) {
    if (existsSync(join(nyarRoot, forbiddenPackage))) {
        fail(`禁止建立 ${forbiddenPackage} 工程实体包`);
    }
}

// Package manifest dependency checks.
const languageManifest = join(nyarRoot, 'nyar.language.valkyrie', 'legion.von');
if (existsSync(languageManifest)) {
    const text = readFileSync(languageManifest, 'utf8');
    for (const forbidden of ['nyar.emitter', 'std.data.binary.x64', 'std.data.binary.pe', 'nyar.language.native']) {
        if (text.includes(`"${forbidden}"`)) {
            fail(`nyar.language.valkyrie 清单不得依赖 ${forbidden}`);
        }
    }
}
const emitterManifest = join(nyarRoot, 'nyar.emitter', 'legion.von');
if (existsSync(emitterManifest)) {
    const text = readFileSync(emitterManifest, 'utf8');
    for (const forbidden of ['nyar.language.valkyrie', 'nyar.language.native']) {
        if (text.includes(`"${forbidden}"`)) {
            fail(`nyar.emitter 清单不得依赖 ${forbidden}`);
        }
    }
}
const workspaceManifest = join(nyarRoot, '..', 'legions.von');
if (existsSync(workspaceManifest)) {
    const text = readFileSync(workspaceManifest, 'utf8');
    if (text.includes('nyar.language.native')) {
        fail('nyar 工作区清单仍包含 nyar.language.native');
    }
    if (text.includes('"projects/nyar.language"')) {
        fail('nyar 工作区清单仍包含旧 nyar.language 成员');
    }
    if (!text.includes('"projects/nyar.language.valkyrie"')) {
        fail('nyar 工作区清单缺少 nyar.language.valkyrie 成员');
    }
}

// Source boundary checks.
const languageFiles = walk(join(nyarRoot, 'nyar.language.valkyrie', 'source'), path => path.endsWith('.v'));
const languageForbidden = [
    'nyar.emitter',
    'std.data.binary.x64',
    'std.data.binary.pe',
    'X64Instruction',
    'X64Encoder',
    'Rax', 'Rcx', 'Rdx', 'Rsp',
    'MovRegImm32', 'SubRsp', 'AddRsp',
    'shadow space', 'PE RVA', 'IAT',
];
for (const file of languageFiles) {
    const text = readFileSync(file, 'utf8');
    for (const token of languageForbidden) {
        if (text.includes(token)) {
            fail(`语言包出现目标/机器概念 ${token}: ${relative(repoRoot, file)}`);
        }
    }
}

// Semantic identity and observability must not depend on fabricated symbol text
// or a sample-specific module number. These are producer-side violations; a
// diagnostic spelling or a final object-format name is allowed only in its own
// owner layer.
const languageIdentityForbidden = ['module_index == 501', '__nyar_locale_bundle__',
    '$ov', '$if_result_', '__for_iterator', '_type_key_index', '_free_method_index',
    'valkyrie_alias_resolution_limit', 'valkyrie_normalize_optional', 'type_is_std_option',
];
for (const file of languageFiles) {
    const text = readFileSync(file, 'utf8');
    for (const token of languageIdentityForbidden) {
        if (text.includes(token)) {
            fail(`语言语义层出现样例编号或伪资源身份 ${token}: ${relative(repoRoot, file)}`);
        }
    }
}

// Ordinary calls must resolve through declarations and contracts. These names
// are valid user symbols; they may not trigger compiler-owned fallback paths.
const dispatchByLiteral = /\b(?:call_name|method_name|operator_name|spelling|receiver_type|operand_type)\s*(?:==|!=)\s*"[^"\n]+"/;
const legacyOperator = /\b(?:x64_lower_concat|valkyrie_binary_operator_is_concat|valkyrie_is_concat_operator|owner_builtin|concat_bind|BinaryOperator|UnaryOperator|Logical|ShortCircuit)\b/;
for (const file of languageFiles) {
    const source = readFileSync(file, 'utf8').replace(/^\s*#.*$/gm, '');
    // Lint examines surface syntax but cannot influence binding or emission.
    if (!file.endsWith('lint.v') && dispatchByLiteral.test(source)) {
        fail('Call dispatch compares a name, operand or spelling to a literal: ' + relative(repoRoot, file));
    }
    if (legacyOperator.test(source)) fail('Legacy operator dispatch: ' + relative(repoRoot, file));
    if (/\blambda#/.test(source)) fail('Synthetic closure name: ' + relative(repoRoot, file));
    if (/\b(?:PrimitiveType|PrimitiveDefinition|PrimitiveLayout|IntegerOperation|FloatOperation|valkyrie_primitive_catalog|primitive_entry_for_type|selected_provider)\b/.test(source)) {
        fail('Language-owned model catalogue or provider shortcut: ' + relative(repoRoot, file));
    }
    if (/\b(?:callee|path|constructor)\s*(?:==|!=)\s*"(?:integer|floating|logic|text)\./.test(source)) {
        fail('Analysis constructor selected by spelling: ' + relative(repoRoot, file));
    }
}

for (const file of walk(projectsRoot, path => path.endsWith('.v'))) {
    const source = readFileSync(file, 'utf8').replace(/^\s*#.*$/gm, '');
    if (/\[\s*\w+_operator\b/.test(source)) fail('Platform operator attribute: ' + relative(repoRoot, file));
    // Catch moved declarations and provider targets. A buffer or pointer
    // contract in a platform package does not define primitive arithmetic.
    if (/\bstd(?:::|\.)primitive(?:::|\.)__[iuf]\d+_/.test(source) ||
        (/^\s*namespace!?\s+std\.primitive\s*;/m.test(source) && /\b__[iuf]\d+_/.test(source))) {
        fail('Private numeric operation: ' + relative(repoRoot, file));
    }
}
const standard = join(projectsRoot, 'std');
for (const file of walk(standard, path => path.endsWith('.v'))) {
    const source = readFileSync(file, 'utf8');
    if (/^\s*using\s+nyar\b/m.test(source)) fail('Standard library imports an analysis tool: ' + relative(repoRoot, file));
    const local = relative(standard, file).split('\\').join('/');
    if (/^source\/(?:primitive|foundation)\//.test(local) && /\[\s*host_(?:contract|provider)\b/.test(source)) {
        fail('Numeric operation delegated to host: ' + relative(repoRoot, file));
    }
    if (local.startsWith('source/foundation/')) {
        if (/\[\s*primitive\b(?!\s*\(\s*[\w.]+\s*\()/.test(source)) fail('Expected a constructor call: ' + relative(repoRoot, file));
    }
}

const emitterFiles = walk(join(nyarRoot, 'nyar.emitter'), path => path.endsWith('.v') && !path.includes(`${join('projects', 'nyar._', 'projects', 'nyar.language.native')}`));
const emitterForbiddenNaming = [
    'nyar.emitter.native.lir',
    'nyar.lir',
    'nyar.llir',
    'NativeLir',
    'X64Lir',
    'LIR',
    'LLIR',
];
for (const file of emitterFiles) {
    const text = readFileSync(file, 'utf8');
    for (const token of emitterForbiddenNaming) {
        if (text.includes(token)) {
            fail(`发射器出现已撤销的 LIR/LLIR 工程命名 ${token}: ${relative(repoRoot, file)}`);
        }
    }
}
const emitterForbidden = [
    'nyar.language.valkyrie',
    'ValkyrieFunctionSymbol',
    'ValkyrieType',
    'ValkyrieSpan',
    'ValkyrieBinaryOperator',
    'MirModule',
    'MirFunction',
    'MirBlock',
    'MirInstruction',
    'NativeInstruction',
    'NativeAbi',
    'NativeScalar',
    'NativeMachine',
];
for (const file of emitterFiles) {
    const text = readFileSync(file, 'utf8');
    for (const token of emitterForbidden) {
        if (text.includes(token)) {
            fail(`发射器出现语言私有概念 ${token}: ${relative(repoRoot, file)}`);
        }
    }
}
// 导入身份必须保持结构化：禁止伪符号前缀、写死宿主可执行文件名与旧的声明键表。
const emitterForbiddenImportPseudonyms = ['@node:', '@win32:', '"node.exe"', 'decl_keys', 'decl_slots'];
for (const file of emitterFiles) {
    const text = readFileSync(file, 'utf8');
    for (const token of emitterForbiddenImportPseudonyms) {
        if (text.includes(token)) {
            fail(`发射器出现导入伪符号或旧别名表 ${token}: ${relative(repoRoot, file)}`);
        }
    }
}

// Transitive dependency closure checks: language analysis must not require any
// target emitter or binary format package, and emitter must not reach language.
const manifestByName = new Map();
for (const file of walk(projectsRoot, path => path.endsWith('legion.von'))) {
    const text = readFileSync(file, 'utf8');
    const match = text.match(/\bname\s*:\s*"([^"]+)"/);
    if (match) manifestByName.set(match[1], file);
}
function manifestDeps(name, seen = new Set()) {
    if (seen.has(name)) return seen;
    seen.add(name);
    const file = manifestByName.get(name);
    if (!file) return seen;
    const text = readFileSync(file, 'utf8');
    const depsBlock = text.match(/dependencies\s*:\s*\{([\s\S]*?)\n\s*\}/);
    if (!depsBlock) return seen;
    for (const match of depsBlock[1].matchAll(/"([^"]+)"\s*:\s*\{\s*version\s*:/g)) {
        manifestDeps(match[1], seen);
    }
    return seen;
}
const languageClosure = manifestDeps('nyar.language.valkyrie');
for (const forbidden of ['nyar.emitter', 'nyar.language.native', 'std.data.binary.x64', 'std.data.binary.pe']) {
    if (languageClosure.has(forbidden)) {
        fail(`nyar.language.valkyrie 依赖闭包不得包含 ${forbidden}`);
    }
}
const emitterClosure = manifestDeps('nyar.emitter');
for (const forbidden of ['nyar.language.valkyrie', 'nyar.language.native']) {
    if (emitterClosure.has(forbidden)) {
        fail(`nyar.emitter 依赖闭包不得包含 ${forbidden}`);
    }
}

// 纯单指令格式库边界：std.data.binary.x64 只做 x86-64 指令编码/解码，不认识语言、
// 发射器、标签回填、导入或容器格式。
const x64LibraryRoot = join(projectsRoot, 'std.data._', 'std.data.binary.x64');
const x64LibraryFiles = walk(join(x64LibraryRoot, 'source'), path => path.endsWith('.v'));
const x64LibraryForbidden = [
    'nyar', 'valkyrie', 'legion',
    'LabelId', 'DataLabel', 'X64Fixup', 'X64EncodedModule',
    'Emitter', 'Import', 'pe_image', 'PeX64', 'Win64',
];
for (const file of x64LibraryFiles) {
    const text = readFileSync(file, 'utf8');
    for (const token of x64LibraryForbidden) {
        if (text.includes(token)) {
            fail(`x64 指令格式库出现非指令职责概念 ${token}: ${relative(repoRoot, file)}`);
        }
    }
}
const x64LibraryManifest = join(x64LibraryRoot, 'legion.von');
if (existsSync(x64LibraryManifest)) {
    const text = readFileSync(x64LibraryManifest, 'utf8');
    for (const forbidden of ['std.data.binary.pe', 'nyar.emitter', 'nyar.language.valkyrie', 'legion.tools']) {
        if (text.includes(`"${forbidden}"`)) {
            fail(`std.data.binary.x64 清单不得依赖 ${forbidden}`);
        }
    }
}

// 平台发射边界：x64 发射器不装配 PE 容器；容器布局只归 native/link。
const x64EmitterRoot = join(nyarRoot, 'nyar.emitter', 'source', 'native', 'x64');
const x64EmitterFiles = walk(x64EmitterRoot, path => path.endsWith('.v'));
const x64EmitterForbidden = ['PeX64', 'emitter_build_pe_image', 'std.data.binary.pe', 'PE 头', 'SectionHeader'];
for (const file of x64EmitterFiles) {
    const text = readFileSync(file, 'utf8');
    for (const token of x64EmitterForbidden) {
        if (text.includes(token)) {
            fail(`x64 发射器混入容器格式知识 ${token}: ${relative(repoRoot, file)}`);
        }
    }
}

// Node 宿主桥只声明宿主导入与命名，不绑定 Windows/x64 或具体可执行文件名。
const nodeHostRoot = join(nyarRoot, 'nyar.emitter', 'source', 'native', 'host', 'node');
for (const file of walk(nodeHostRoot, path => path.endsWith('.v'))) {
    const text = readFileSync(file, 'utf8');
    for (const token of ['windows-msvc', 'x86_64', 'node.exe', '@node:']) {
        if (text.includes(token)) {
            fail(`Node 宿主桥绑定平台或写死库名 ${token}: ${relative(repoRoot, file)}`);
        }
    }
}

// 构建上下文不得从当前工作目录路径猜宿主平台。
const buildContextFile = join(projectsRoot, 'legion._', 'projects', 'legion.tools', 'source', 'build_context.v');
if (existsSync(buildContextFile)) {
    const text = readFileSync(buildContextFile, 'utf8');
    for (const token of ['legion_host_target', '0x58']) {
        if (text.includes(token)) {
            fail(`构建上下文出现路径猜平台或固定字节哨兵 ${token}: ${relative(repoRoot, buildContextFile)}`);
        }
    }
}

const plannerFile = join(projectsRoot, 'legion._', 'projects', 'legion.tools', 'source', 'build_planner.v');
if (existsSync(plannerFile)) {
    const text = readFileSync(plannerFile, 'utf8');
    if (text.includes('__nyar_locale_bundle__')) {
        fail(`Legion 构建计划不得伪造 locale 源文件: ${relative(repoRoot, plannerFile)}`);
    }
}

const hirFile = join(valkyrieRoot, 'source', 'hir', 'module.v');
const mirFile = join(valkyrieRoot, 'source', 'mir', 'ssa.v');
const adapterRoot = join(nyarRoot, 'valkyrie.toolchain', 'source');
const plannerRoot = join(projectsRoot, 'legion._', 'projects', 'legion.tools', 'source');
for (const dep of manifestDeps('legion.tools')) {
    if (/^(?:std\.data\.text\.valkyrie|nyar\.language\.|nyar\.emitter|valkyrie\.toolchain|std\.data\.binary\.(?:x64|pe))/.test(dep)) {
        fail('Legion planning depends on a language or machine implementation: ' + dep);
    }
}
for (const file of walk(plannerRoot, path => path.endsWith('.v'))) {
    const source = readFileSync(file, 'utf8').replace(/^\s*#.*$/gm, '');
    if (/\b(?:x64|x86_64|X64\w+|Mir\w+|Hir\w+|ValkyriePackageInput|LegionArchitecture|LegionBackendFamily|legion\.legacy|std\.data\.text\.valkyrie|nyar\.language|nyar\.emitter|valkyrie\.toolchain)\b/.test(source)) {
        fail('Legion planner owns a language or target decision: ' + relative(repoRoot, file));
    }
}
if (!existsSync(adapterRoot)) fail('Missing registered language/target adapter');
const sourceBinder = join(valkyrieRoot, 'source', 'callable_source.v');
const typeHostBinder = join(valkyrieRoot, 'source', 'type_hosts.v');
const callableProviderBinder = join(valkyrieRoot, 'source', 'semantic.v');
for (const file of [...languageFiles, ...walk(adapterRoot, path => path.endsWith('.v'))]) {
    const code = readFileSync(file, 'utf8').replace(/^\s*#.*$/gm, '');
    if ((file !== sourceBinder && /\.name\s*(?:==|!=)\s*"c"/.test(code))
        || (file !== sourceBinder && file !== typeHostBinder && /"host_contract"/.test(code))
        || (file !== callableProviderBinder && file !== typeHostBinder && /\.name\s*(?:==|!=)\s*"host_provider"/.test(code))) {
        fail('Host and C attributes must be bound by their declaration owner: ' + relative(repoRoot, file));
    }
    if (/\bhost_declaration_empty_body\b|\bis_contract\s*:\s*bool\b|\bforeign_import\s*:\s*Option\s*<\s*ForeignCImport\s*>/.test(code)) {
        fail('Callable implementation must have a single source: ' + relative(repoRoot, file));
    }
}
for (const file of walk(join(valkyrieRoot, 'source'), path => path.endsWith('.v'))) {
    const text = readFileSync(file, 'utf8');
    if (/\b(?:X64CallRecipe|x64_operator_recipe|x64_synthetic_operation|ClosureLocalCall)\b/.test(text)) {
        fail('Target recipe or indirect-call marker escaped into language analysis: ' + relative(repoRoot, file));
    }
}
for (const file of walk(adapterRoot, path => path.endsWith('.v'))) {
    const text = readFileSync(file, 'utf8');
    if (legacyOperator.test(text) || dispatchByLiteral.test(text)) fail('Operator dispatch in target projection: ' + relative(repoRoot, file));
    if (/\b(?:valkyrie_parse_i64_literal|valkyrie_parse_integer_bits|valkyrie_integer_magnitude|valkyrie_float_input|valkyrie_float_suffix|round_decimal|mir_function_external_import)\b/.test(text)) {
        fail('Target reinterprets source literals or FFI attributes: ' + relative(repoRoot, file));
    }
}
for (const file of [hirFile, mirFile, ...walk(adapterRoot, path => path.endsWith('.v'))]) {
    const text = readFileSync(file, 'utf8');
    if (/\bBuiltin(?:Raise|IsEmpty|ArrayPush|LeadingZeros|TrailingZeros|CountOnes|CountZeros|ToBits)\b/.test(text)) {
        fail('Retired name-based builtin operation: ' + relative(repoRoot, file));
    }
    if (file === hirFile || file === mirFile) {
        if (/\b(?:IntegerLiteral|FloatLiteral|PatternInteger|PatternFloat|ConstInt|ConstFloat)\s*\{[^}]*:\s*utf8\b/.test(text)) {
            fail('Numeric IR payload retains source text: ' + relative(repoRoot, file));
        }
        if (/\b(?:declaration|into_iterator_declaration|next_declaration)\s*:\s*i32\b/.test(text)) {
            fail('Untyped declaration reference in IR: ' + relative(repoRoot, file));
        }
    }
}

if (failures.length > 0) {
    console.error('architecture boundary violations:');
    for (const failure of failures) console.error(' - ' + failure);
    process.exit(1);
}
console.log('architecture boundaries clean');
