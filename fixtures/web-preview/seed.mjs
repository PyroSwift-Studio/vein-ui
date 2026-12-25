// Validate the pinned emitter's complete IR input set, not just its row count.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { lstatSync, readdirSync, readFileSync, realpathSync } from 'node:fs'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'

export const metadata = '0020-library_metadata.ll'
export const runtime = '0021-rt.ll'
export const triple = 'target triple = "wasm32-unknown-unknown"'
export const layout = 'target datalayout = "e-m:e-p:32:32-p10:8:8-p20:8:8-i64:64-i128:128-n32:64-S128-ni:1:10:20"'
export const sha256 = bytes => createHash('sha256').update(bytes).digest('hex')
const readRegular = path => {
  assert.ok(lstatSync(path).isFile(), 'not a regular file: ' + path)
  return readFileSync(path)
}

export function verifySeed(dir, clang, digestTool, entry = "preview") {
  const lines = readRegular(join(dir, 'MANIFEST.txt')).toString('utf8').trimEnd().split('\n')
  assert.deepEqual(lines.slice(0, 3), ['schema: b2.seed.ir.v1', 'entry: ' + entry, 'target: wasm32-unknown-unknown'])
  // Split compilation is only qualified for this observed emitter identity.
  // Full matching Clang/LLD toolchains use the stock lane instead.
  assert.equal(lines[3], 'cc: b1e48a7f21bae08cfa0b7e29d73fb05bbcf2fbcb56b3faffa1e4dd68636e97eb', 'unqualified seed compiler identity')
  assert.equal(lines[4], 'cc-path: ' + clang, 'emitter compiler path mismatch')
  assert.match(lines[5], /^cflags: .+ --target=wasm32-unknown-unknown$/)
  const actual = new Set(readdirSync(dir).filter(n => n.endsWith('.ll')))
  const seen = new Set()
  const receipts = []
  assert.deepEqual([...actual].filter(n => n.endsWith('-library_metadata.ll')), [metadata], 'expected unique exact metadata shard')
  assert.deepEqual([...actual].filter(n => n.endsWith('-rt.ll')), [runtime], 'expected unique exact runtime shard')
  for (const row of lines.slice(6)) {
    const m = /^([0-9]{4}-[a-zA-Z0-9_]+\.ll) ([1-9][0-9]*) ([0-9a-f]{64})$/.exec(row)
    assert.ok(m, 'invalid IR manifest row: ' + row)
    const [, name, size, digest] = m
    assert.ok(!seen.has(name), 'duplicate IR manifest entry: ' + name)
    assert.ok(actual.has(name), 'manifest member missing: ' + name)
    seen.add(name)
    const bytes = readRegular(join(dir, name))
    assert.equal(String(bytes.length), size, 'IR size mismatch: ' + name)
    receipts.push({name, digest, sha256: sha256(bytes)})
    const ir = bytes.toString('utf8').trimEnd().split('\n')
    assert.equal(ir.filter(l => l.startsWith('target triple')).length, 1, 'invalid target triple count: ' + name)
    assert.ok(ir.includes(triple), 'target triple mismatch: ' + name)
    if (name === metadata) {
      // Exact pinned emitter grammar: metadata is only typed i32 pairs.
      // Do not permit declarations, definitions, module asm or other executable IR.
      assert.ok(ir.length > 1 && ir[0] === triple, 'metadata target header mismatch')
      assert.ok(ir.slice(1).every(line => /^@\.fn_[0-9a-f]{32} = hidden unnamed_addr constant \{ i32, i32 \} \{ i32 [0-9]+, i32 [0-9]+ \}, align 4$/.test(line)), 'metadata is not constants-only')
    } else {
      assert.equal(ir.filter(l => l.startsWith('target datalayout')).length, 1, 'invalid target layout count: ' + name)
      assert.ok(ir.includes(layout), 'target layout mismatch: ' + name)
    }
  }
  assert.deepEqual([...seen].sort(), [...actual].sort(), 'IR manifest does not cover all actual shards')
  const computed = execFileSync(digestTool, receipts.map(r => join(dir, r.name)), { encoding: 'utf8' }).trim().split('\n')
  assert.equal(computed.length, receipts.length, 'digest helper output count')
  for (let i = 0; i < receipts.length; i++) {
    assert.equal(computed[i], receipts[i].digest, 'IR domain-separated BLAKE3 mismatch: ' + receipts[i].name)
  }
  return { shards: seen.size, seedCompilerIdentity: lines[3].slice(4), compilerPath: clang, receipts }
}

if (import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  const result = verifySeed(process.argv[2], process.argv[3], process.argv[4], process.argv[5])
  console.log('Verified ' + result.shards + ' distinct original IR shards (BLAKE3 derive-key b2.unit.bytes.v2); seed cc=' + result.seedCompilerIdentity)
  for (const receipt of result.receipts) console.log(receipt.sha256 + '  ' + receipt.name)
}
