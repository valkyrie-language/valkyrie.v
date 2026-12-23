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
];
for (const file of emitterFiles) {
    const text = readFileSync(file, 'utf8');
    for (const token of emitterForbidden) {
        if (text.includes(token)) {
            fail(`发射器出现语言私有概念 ${token}: ${relative(repoRoot, file)}`);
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

if (failures.length > 0) {
    console.error('architecture boundary violations:');
    for (const failure of failures) console.error(' - ' + failure);
    process.exit(1);
}
console.log('architecture boundaries clean');