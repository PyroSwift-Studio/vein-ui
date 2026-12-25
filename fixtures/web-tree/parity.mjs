import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
const [canvasFile,gpuFile,fallbackFile]=process.argv.slice(2)
const load=async p=>JSON.parse(await readFile(p,'utf8')).result
const canvas=await load(canvasFile), gpu=await load(gpuFile), fallback=await load(fallbackFile)
assert.equal(canvas.length,6);assert.equal(gpu.length,6);assert.equal(fallback.length,6)
let maxColorDelta=0
for(let i=0;i<6;i++) {
  const a=canvas[i]
  for(const b of [gpu[i],fallback[i]]) {
    for(const k of ['dpr','width','height','geometry','oracle','can','ink']) assert.deepEqual(b[k],a[k],`${k} differs at ${i}`)
    assert.deepEqual(b.pixels.points,a.pixels.points)
    for(const k of Object.keys(a.pixels.n)) {
      const delta=Math.abs(a.pixels.n[k]-b.pixels.n[k])/a.pixels.n[k]
      assert.ok(delta<=0.06,`${k} coverage ${delta} exceeds 6% AA tolerance`)
      maxColorDelta=Math.max(delta,maxColorDelta)
    }
  }
  assert.equal(gpu[i].status,'Vein / Blood Wasm / WebGPU')
  assert.equal(fallback[i].status,'Vein / Blood Wasm / Canvas 2D')
  assert.ok(gpu[i].adapter)
  assert.ok(fallback[i].fallthrough)
}
console.log(JSON.stringify({qualified:6,adapter:gpu[0].adapter,maxColorDelta,exactFramePlanes:true,exactTextInk:true,exactInteriorPixels:true,physicalScanout:false}))
