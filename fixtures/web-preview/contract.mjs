import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

const dir = resolve(process.argv[2])
const { ABI_VERSION, HEADER_WORDS, HEADER_BYTES, STRIDE } = await import(pathToFileURL(dir + '/abi.js'))
const { openWindow } = await import(pathToFileURL(dir + '/window.js'))
const bytes = await readFile(dir + '/surface.wasm')
const mod = new WebAssembly.Module(bytes)
assert.deepEqual(WebAssembly.Module.imports(mod), [])
const exports = WebAssembly.Module.exports(mod)
for (const name of ['memory', 'blood_alloc', 'blood_free', 'open_surface', 'step_surface', 'edit_surface', 'close_surface', ...['quads','tris','icons','runs','glyphs','strokes','images','clips','text','controls','names','surfaces'].map(s => 'read_surface_' + s)]) {
  assert.ok(exports.some(e => e.name === name && e.kind === (name === 'memory' ? 'memory' : 'function')), name)
}
assert.equal(HEADER_WORDS, 32)
assert.equal(HEADER_BYTES, 128)
const { exports: e } = await WebAssembly.instantiate(mod, {})
e.__wasm_call_ctors?.()
const h = e.open_surface(416, 134, 0)
const p = e.blood_alloc(HEADER_BYTES + 16, 16) >>> 0
const fence = () => new Uint8Array(e.memory.buffer, p, HEADER_BYTES + 16)
fence().fill(0xa5)
assert.equal(e.step_surface(0n, 1n, 0, 0, 0, 0, p, 32), 0)
assert.ok(fence().every(v => v === 0xa5))
assert.equal(e.step_surface(h, 1n, 0, 0, 0, 0, p, 31), 0)
assert.ok(fence().every(v => v === 0xa5))
assert.notEqual(e.step_surface(h, 2n, 0, 0, 0, 0, p, 32), 0)
const header = new DataView(e.memory.buffer, p, HEADER_BYTES)
assert.equal(header.getUint32(0, true), ABI_VERSION)
assert.equal(header.getUint32(44, true), 3)
assert.ok(fence().subarray(128).every(v => v === 0xa5))
const count = header.getUint32(8, true)
assert.ok(count > 1)
const q = e.blood_alloc(count * STRIDE.quad, 16) >>> 0
const quad = () => new Uint8Array(e.memory.buffer, q, count * STRIDE.quad)
quad().fill(0xa5)
assert.equal(e.read_surface_quads(h, q, count - 1), count)
assert.ok(quad().every(v => v === 0xa5))
assert.equal(e.read_surface_quads(h, q, count), count)
assert.ok(quad().some(v => v !== 0xa5))
assert.ok(e.close_surface(h))
assert.equal(e.step_surface(h, 3n, 0, 0, 0, 0, p, 32), 0)
e.blood_free(q, count * STRIDE.quad)
e.blood_free(p, HEADER_BYTES + 16)

// Observe an actual instance created by the upstream JS loader. Do not replace exports.
const instantiate = WebAssembly.instantiate
let memory
WebAssembly.instantiate = async (...args) => {
  const result = await instantiate(...args)
  memory = result.instance.exports.memory
  return result
}
let ui
try { ui = await openWindow(bytes, 416, 134, false) }
finally { WebAssembly.instantiate = instantiate }
const frame = ui.step(1)
const old = frame.quads
const saved = old.slice()
memory.grow(1)
assert.equal(old.byteLength, 0)
const fresh = ui.step(2)
assert.equal(fresh.quads.buffer, memory.buffer)
assert.equal(fresh.memoryBytes, memory.buffer.byteLength)
assert.deepEqual(fresh.quads, saved)
ui.close()
console.log(JSON.stringify({ imports: 0, exports: exports.map(x => x.name), abi: ABI_VERSION, headerWords: HEADER_WORDS, quads: count, bounds: 'short-header and short-plane canaries intact', memoryGrowth: 'old view detached, fresh bytes verified', staleHandle: 'rejected' }))
