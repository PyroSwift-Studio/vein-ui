import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { corruptExport } from './corrupt-export.mjs'

const dir = resolve(process.argv[2])
const wasm = await readFile(join(dir, 'surface.wasm'))
const { openWindow } = await import(pathToFileURL(join(dir, 'window.js')).href)
const { HEADER, EV, A11Y_ACT, STROKE, TRI, STROKE_CAP_ROUND, STROKE_CAP_DASH, TRI_SHARP_AB, TRI_SHARP_BC, TRI_SHARP_CA, NO_CLIP } =
  await import(pathToFileURL(join(dir, 'abi.js')).href)

assert.deepEqual(STROKE, { ctrl: 0, endW: 16, arc: 32, ink: 40, meta: 48 })
assert.deepEqual(TRI, { a: 0, b: 8, c: 16, inkA: 24, inkB: 32, inkC: 40, meta: 48 })

const { instance: { exports: e } } = await WebAssembly.instantiate(wasm, {})
e.__wasm_call_ctors?.()
const epoch = 0x51a71a1012345678n
const handle = e.open_surface(880, 400, 1, epoch)
assert.ok(handle, 'spatial surface opens')

const hp = e.blood_alloc(128, 16)
const view = () => new DataView(e.memory.buffer, hp, 128)
const word = i => Number(e.web_spatial_word(handle, epoch, i))
let stamp = [0n, 0n]
let now = 1000000n
const step = (kind = 0, mods = 0, a = 0, b = 0, basis = stamp, nonce = epoch) =>
  e.step_surface(handle, ++now, kind, mods, a, b, nonce, ...basis, hp, 32)
const compose = (drawn = 1) => {
  if (view().getUint32(108, true) === 0) return
  assert.equal(view().getUint32(108, true), 1)
  stamp = [view().getBigUint64(112, true), view().getBigUint64(120, true)]
  assert.ok(e.web_receipt(handle, epoch, ...stamp, drawn))
}

assert.equal(step(), 1)
const nTris = view().getUint32(HEADER.tris, true)
const nStrokes = view().getUint32(HEADER.strokes, true)
const nQuads = view().getUint32(HEADER.quads, true)
const nCtrl = view().getUint32(HEADER.controls, true)
const nRuns = view().getUint32(HEADER.runs, true)
assert.ok(nTris > 0 && nTris <= 256, `tris=${nTris}`)
assert.ok(nStrokes > 0 && nStrokes <= 512, `strokes=${nStrokes}`)
assert.ok(nQuads > 0 && nQuads <= 512, `quads=${nQuads}`)
assert.ok(nCtrl > 0 && nCtrl <= 128, `controls=${nCtrl}`)
assert.ok(nRuns > 0 && nRuns <= 128, `runs=${nRuns}`)
assert.ok(word(0) <= 512, 'bounded candidate visits')
assert.equal(word(7), 1, 'initial selected marker is 1')
assert.equal(word(8), 1, 'initial inspector selection is 1')
assert.equal(word(13), 1024, 'initial zoom is 1.0')
assert.ok(e.memory.buffer.byteLength <= 256 * 1024 * 1024)

// Uncomposed input and foreign epoch must be rejected.
assert.equal(step(EV.scroll, 0, -160 * 16, 0), 0, 'uncomposed scroll refused')
assert.equal(step(EV.key, 0, 43, 0, stamp, epoch + 1n), 0, 'foreign epoch refused')
compose(1)

// Stale stamp refused.
const oldStamp = stamp
assert.equal(step(EV.key, 0, 43), 1, 'zoom in with +')
compose(1)
assert.equal(word(13), 2048, 'zoom is 2.0')
assert.equal(step(EV.key, 0, 45, 0, oldStamp), 0, 'stale stamp refused')
assert.equal(step(EV.key, 0, 45), 1, 'zoom out to 1.0')
compose(1)
assert.equal(word(13), 1024)

// Pan via EV_MOVE + EV_SCROLL inside map pane.
assert.equal(step(EV.move, 0, 200 * 16, 200 * 16), 1); compose(1)
assert.equal(step(EV.scroll, 0, -160 * 16, -80 * 16), 1); compose(1)
assert.equal(word(11), 160 * 16, 'panned x=160')
assert.equal(word(12), 80 * 16, 'panned y=80')
assert.equal(word(7), 1, 'selection survives pan')

// Reset camera with '0'.
assert.equal(step(EV.key, 0, 48), 1); compose(1)
assert.equal(word(11), 0)
assert.equal(word(12), 0)
assert.equal(word(13), 1024)

// Environment DPR transitions & visibility loss cancel.
assert.ok(e.web_set_environment(handle, epoch, 1.25, 1, 3, ++now))
assert.equal(step(), 1); compose(1)
assert.ok(e.web_set_environment(handle, epoch, 2.0, 1, 3, ++now))
assert.equal(step(), 1); compose(1)
assert.ok(e.web_set_environment(handle, epoch, 2.0, 1, 2, ++now), 'hide surface')
assert.equal(step(), 0, 'hidden surface steps nothing')
assert.ok(e.web_set_environment(handle, epoch, 1.0, 1, 3, ++now), 'show surface')
assert.equal(step(), 1); compose(1)

e.close_surface(handle, epoch)
assert.equal(step(), 0)
console.log(`PASS: spatial Wasm contract (tris=${nTris}, strokes=${nStrokes}, quads=${nQuads}, controls=${nCtrl}, runs=${nRuns})`)

// Raw invalid tri/stroke plane negative controls: every malformed byte must fail
// inside openWindow before the compositor callback is ever invoked.
const f32Bits = v => { const b = new ArrayBuffer(4); new DataView(b).setFloat32(0, v, true); return new DataView(b).getInt32(0, true) }
const malformedCases = [
  ['tri vertex NaN', 'read_surface_tris', 4, 2, TRI.a, 0x7fc00000, 0x36, /Malformed\/unsupported raw tri/],
  ['tri vertex +Inf', 'read_surface_tris', 4, 2, TRI.b + 4, 0x7f800000, 0x36, /Malformed\/unsupported raw tri/],
  ['tri inkA half-float NaN', 'read_surface_tris', 4, 2, TRI.inkA, 0x7e00, 0x3b, /Malformed\/unsupported raw tri/],
  ['tri inkB non-premultiplied', 'read_surface_tris', 4, 2, TRI.inkB, 0x3c00, 0x3b, /Malformed\/unsupported raw tri/], // r=1.0 while a=0.55
  ['tri clip index out of bounds', 'read_surface_tris', 4, 2, TRI.meta, 4000, 0x36, /Malformed\/unsupported raw tri/],
  ['tri unknown flag bit', 'read_surface_tris', 4, 2, TRI.meta + 4, 64, 0x36, /Malformed\/unsupported raw tri/],
  ['tri reserved meta[2] non-zero', 'read_surface_tris', 4, 2, TRI.meta + 8, 1, 0x36, /Malformed\/unsupported raw tri/],
  ['stroke ctrl NaN', 'read_surface_strokes', 4, 2, STROKE.ctrl, 0x7fc00000, 0x36, /Malformed\/unsupported raw stroke/],
  ['stroke negative half-width', 'read_surface_strokes', 4, 2, STROKE.endW + 8, f32Bits(-1.0), 0x36, /Malformed\/unsupported raw stroke/],
  ['stroke negative length', 'read_surface_strokes', 4, 2, STROKE.endW + 12, f32Bits(-1.0), 0x36, /Malformed\/unsupported raw stroke/],
  ['stroke arc s0 > 1.0', 'read_surface_strokes', 4, 2, STROKE.arc, 0x4000, 0x3b, /Malformed\/unsupported raw stroke/],
  ['stroke negative feather', 'read_surface_strokes', 4, 2, STROKE.arc + 4, 0xbc00, 0x3b, /Malformed\/unsupported raw stroke/],
  ['stroke ink half-float +Inf', 'read_surface_strokes', 4, 2, STROKE.ink, 0x7c00, 0x3b, /Malformed\/unsupported raw stroke/],
  ['stroke ink non-premultiplied', 'read_surface_strokes', 4, 2, STROKE.ink, 0x3c00, 0x3b, /Malformed\/unsupported raw stroke/],
  ['stroke clip index out of bounds', 'read_surface_strokes', 4, 2, STROKE.meta, 4000, 0x36, /Malformed\/unsupported raw stroke/],
  ['stroke dash duty > 255', 'read_surface_strokes', 4, 2, STROKE.meta + 4, 256, 0x36, /Malformed\/unsupported raw stroke/],
  ['stroke unsupported cap flag', 'read_surface_strokes', 4, 2, STROKE.meta + 8, 2, 0x36, /Malformed\/unsupported raw stroke/],
  ['stroke unsupported kind', 'read_surface_strokes', 4, 2, STROKE.meta + 12, 3, 0x36, /Malformed\/unsupported raw stroke/],
]

let failed = 0
for (const [label, name, argc, ptr, offset, value, opcode, pattern] of malformedCases) {
  let invoked = 0
  const ui = await openWindow(corruptExport(wasm, name, argc, ptr, offset, value, opcode), 880, 400, true, () => { invoked++ })
  try {
    assert.throws(() => ui.step(0), pattern)
    assert.equal(invoked, 0)
    assert.equal(ui.dead, true)
    assert.throws(() => ui.step(1), /must be reopened/)
    console.log('REJECTED before compositor: ' + label)
  } catch (err) {
    failed++
    console.error('BYPASS: ' + label + ' ' + err.message)
  } finally {
    ui.close()
  }
}
assert.equal(failed, 0, 'malformed spatial plane must not reach compositor')

// Valid sharp-edge triangle flags + band 1 and round/dash stroke caps + band 1 must be accepted.
let validMod = corruptExport(wasm, 'read_surface_tris', 4, 2, TRI.meta + 4, TRI_SHARP_AB | TRI_SHARP_BC | TRI_SHARP_CA | (1 << 8), 0x36)
validMod = corruptExport(validMod, 'read_surface_strokes', 4, 2, STROKE.meta + 8, STROKE_CAP_ROUND | STROKE_CAP_DASH | (1 << 8), 0x36)
let accepted = 0
const validUi = await openWindow(validMod, 880, 400, true, f => {
  assert.ok(f.triCount > 0 && f.strokeCount > 0)
  accepted++
})
validUi.step(0)
assert.equal(accepted, 1)
validUi.close()
console.log('ACCEPTED valid TRI_SHARP_* + band and STROKE_CAP_* + band')
