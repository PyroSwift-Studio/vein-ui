import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const [canvasFile, gpuFile, oracleFile] = process.argv.slice(2)
const canvas = JSON.parse(await readFile(canvasFile, 'utf8'))
const gpu = JSON.parse(await readFile(gpuFile, 'utf8'))
const oracle = JSON.parse(await readFile(oracleFile, 'utf8'))

assert.equal(gpu.adapter?.isFallbackAdapter, false, 'WebGPU must be non-fallback')
assert.ok(canvas.p95Ms <= 200, `Canvas 2D p95=${canvas.p95Ms}`)
assert.ok(gpu.p95Ms <= 200, `WebGPU p95=${gpu.p95Ms}`)

const tolCross = { bg: 4, markerSel: 4, markerUnsel: 4, inspRow: 4, mapEdge: 6, tri: 8, selRing: 24, cubicMid: 24, quadMid: 24 }
let maxCrossDiff = 0
let maxMetalDiff = 0

for (const dpr of ['1', '1.25', '2']) {
  const cPx = canvas.samplesByDpr[dpr]
  const gPx = gpu.samplesByDpr[dpr]
  assert.ok(cPx && gPx, `missing DPR=${dpr} samples`)
  for (const [k, cv] of Object.entries(cPx)) {
    const gv = gPx[k]
    const diff = Math.max(Math.abs(cv[0] - gv[0]), Math.abs(cv[1] - gv[1]), Math.abs(cv[2] - gv[2]))
    assert.ok(diff <= (tolCross[k] ?? 12), `DPR=${dpr} ${k} Canvas2D vs WebGPU mismatch: c=${JSON.stringify(cv)} g=${JSON.stringify(gv)} diff=${diff}`)
    maxCrossDiff = Math.max(maxCrossDiff, diff)
  }
  const mScale = oracle.scales?.[dpr]
  if (mScale) {
    for (const [k, mv] of Object.entries(mScale.rgba)) {
      for (const bv of [cPx[k], gPx[k]]) {
        const diff = Math.max(Math.abs(bv[0] - mv[0]), Math.abs(bv[1] - mv[1]), Math.abs(bv[2] - mv[2]))
        maxMetalDiff = Math.max(maxMetalDiff, diff)
      }
    }
  }
}

let maxDirectBandDiff = 0
assert.ok(canvas.directMultiBand && gpu.directMultiBand, 'missing direct multi-band samples')
for (const k of ['triB0', 'triB1', 'strokeB0', 'strokeB1', 'tri1OverStroke0', 'stroke2OverTri0']) {
  const cv = canvas.directMultiBand[k]
  const gv = gpu.directMultiBand[k]
  assert.ok(cv && gv, `missing directMultiBand.${k}`)
  const diff = Math.max(Math.abs(cv[0] - gv[0]), Math.abs(cv[1] - gv[1]), Math.abs(cv[2] - gv[2]))
  assert.ok(diff <= 2, `directMultiBand ${k} Canvas2D vs WebGPU mismatch: c=${JSON.stringify(cv)} g=${JSON.stringify(gv)} diff=${diff}`)
  maxDirectBandDiff = Math.max(maxDirectBandDiff, diff)
}

console.log(JSON.stringify({
  qualified: ['1', '1.25', '2'],
  adapter: gpu.adapter,
  maxCrossDiff,
  maxDirectBandDiff,
  maxMetalDiff,
  canvasP95Ms: canvas.p95Ms,
  gpuP95Ms: gpu.p95Ms,
  canvasMemoryGrowthBytes: canvas.memoryGrowthBytes,
  gpuMemoryGrowthBytes: gpu.memoryGrowthBytes,
  physicalScanout: false,
}))
