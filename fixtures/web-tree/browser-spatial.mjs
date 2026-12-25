import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { setTimeout as delay } from 'node:timers/promises'
import { performance } from 'node:perf_hooks'

export async function checkSpatial({ cdp, evaluate, until, url, lane, oraclePath = null }) {
  const oracle = oraclePath ? JSON.parse(await readFile(oraclePath, 'utf8')) : null
  await cdp('Page.enable')
  await cdp('Page.addScriptToEvaluateOnNewDocument', {
    source: `
      const instantiate = WebAssembly.instantiate.bind(WebAssembly)
      WebAssembly.instantiate = async (...args) => {
        const r = await instantiate(...args), e = r.instance.exports
        if (!e.web_spatial_word) return r
        const env = { ...e }
        const w = window.spatialWitness = {
          steps: 0, receipts: 0,
          counts: [0, 0, 0, 0, 0], // controls, quads, tris, strokes, runs
          peak: 0,
          word: i => Number(e.web_spatial_word(w.handle, w.epoch, i)),
          bytes: () => e.memory.buffer.byteLength,
        }
        env.open_surface = (...a) => { const h = e.open_surface(...a); w.handle = h; w.epoch = a[3]; return h }
        env.step_surface = (...a) => {
          w.steps++
          const ok = e.step_surface(...a)
          if (ok === 1) {
            const d = new DataView(e.memory.buffer, a[9], 128)
            const offs = [44, 8, 12, 28, 20]
            for (const [i, o] of offs.entries()) w.counts[i] = Math.max(w.counts[i], d.getUint32(o, true))
            w.peak = Math.max(w.peak, e.memory.buffer.byteLength)
          }
          return ok
        }
        env.web_receipt = (...a) => { const ok = e.web_receipt(...a); if (ok && a[4]) w.receipts++; return ok }
        return { module: r.module, instance: { exports: env } }
      }
      if (navigator.gpu) {
        const get = navigator.gpu.requestAdapter.bind(navigator.gpu)
        navigator.gpu.requestAdapter = async (...a) => {
          const adapter = await get(...a)
          if (adapter) {
            window.spatialAdapter = {
              vendor: adapter.info.vendor,
              architecture: adapter.info.architecture,
              device: adapter.info.device,
              description: adapter.info.description,
              isFallbackAdapter: adapter.info.isFallbackAdapter,
            }
            const reqDev = adapter.requestDevice.bind(adapter)
            adapter.requestDevice = async (...b) => {
              const dev = await reqDev(...b)
              window.testDevice ??= dev
              return dev
            }
          }
          return adapter
        }
      }
    `,
  })

  const gpu = lane === 'spatial-gpu'
  const wantBackend = gpu ? 'WebGPU' : 'Canvas 2D'
  const snap = () => evaluate(`(() => {
    const w = window.spatialWitness
    return w && w.handle ? {
      words: Array.from({ length: 16 }, (_, i) => w.word(i)),
      steps: w.steps, receipts: w.receipts, counts: w.counts, peak: w.peak, bytes: w.bytes(),
      status: document.querySelector('#status')?.textContent ?? '',
      counter: document.querySelector('#counter')?.textContent ?? '',
      adapter: window.spatialAdapter ?? null,
    } : null
  })()`)
  const ready = (minReceipts = 0) => until(async () => {
    const s = await snap()
    return s && s.receipts > minReceipts && s.counter.includes('at rest') && s.status.includes(wantBackend) ? s : null
  }, `spatial ready (${wantBackend})`)

  const samplePoints = oracle?.scales?.['1']?.points ?? null
  assert.ok(samplePoints, 'Metal oracle sample points required')

  const samplesByDpr = {}
  let initialSnap = null

  for (const dpr of [1, 1.25, 2]) {
    const prevReceipts = initialSnap ? (await snap()).receipts : 0
    await cdp('Emulation.setDeviceMetricsOverride', { width: 920, height: 700, deviceScaleFactor: dpr, mobile: false })
    if (dpr === 1) {
      await cdp('Page.navigate', { url: `${url}/spatial.html?backend=${gpu ? 'gpu' : 'canvas'}` })
    } else {
      await delay(100)
      if ((await snap()).receipts === prevReceipts) {
        await evaluate("window.dispatchEvent(new Event('resize'))")
      }
    }
    const cur = await ready(prevReceipts)
    if (!initialSnap) initialSnap = cur
    if (gpu) {
      assert.ok(cur.adapter, 'WebGPU adapter metadata missing')
      assert.equal(cur.adapter.isFallbackAdapter, false, 'WebGPU must use non-fallback adapter')
    }
    const backing = await evaluate(`(() => {
      const s = document.querySelector('#surface'), r = s.getBoundingClientRect()
      const c = document.querySelector('#back')
      return { x: r.x, y: r.y, w: r.width, h: r.height, bw: c.width, bh: c.height, dpr: devicePixelRatio }
    })()`)
    assert.equal(backing.dpr, dpr)
    assert.equal(backing.bw, Math.round(880 * dpr))
    assert.equal(backing.bh, Math.round(400 * dpr))

    // Verify bounded scene counts & AX listbox/option semantics.
    assert.ok(cur.words[0] > 0 && cur.words[0] <= 512, `visits=${cur.words[0]}`)
    assert.ok(cur.words[1] > 0 && cur.words[1] <= 128, `controls=${cur.words[1]}`)
    assert.ok(cur.words[2] > 0 && cur.words[2] <= 512, `strokes=${cur.words[2]}`)
    assert.ok(cur.words[3] > 0 && cur.words[3] <= 256, `tris=${cur.words[3]}`)
    assert.ok(cur.words[4] > 0 && cur.words[4] <= 512, `quads=${cur.words[4]}`)
    assert.ok(cur.words[5] > 0 && cur.words[5] <= 128, `runs=${cur.words[5]}`)
    assert.equal(cur.words[7], 1)

    const axNodes = (await cdp('Accessibility.getFullAXTree')).nodes.filter(n => !n.ignored)
    const listboxes = axNodes.filter(n => n.role?.value === 'listbox')
    assert.ok(listboxes.length >= 2, `expected markers and inspector listboxes, got ${listboxes.length}`)
    const selOpt = axNodes.find(n => n.role?.value === 'option' && n.name?.value === 'S0-0')
    assert.ok(selOpt, 'selected marker option S0-0 in AX tree')
    assert.equal(await evaluate("document.querySelector('#access button[aria-label=\"S0-0\"]')?.getAttribute('aria-selected')"), 'true')

    await delay(50)
    const shot = await cdp('Page.captureScreenshot', { format: 'png', fromSurface: true })
    const pixels = await evaluate(`(async () => {
      const img = await createImageBitmap(await (await fetch('data:image/png;base64,${shot.data}')).blob())
      const c = new OffscreenCanvas(img.width, img.height)
      const ctx = c.getContext('2d')
      ctx.drawImage(img, 0, 0)
      const r = ${JSON.stringify({ x: backing.x, y: backing.y, w: backing.w, h: backing.h })}
      const d = ${dpr}
      const raw = ctx.getImageData(Math.round(r.x * d), Math.round(r.y * d), Math.round(r.w * d), Math.round(r.h * d))
      const at = ([px, py]) => {
        const ix = Math.min(raw.width - 1, Math.max(0, Math.floor(px * d)))
        const iy = Math.min(raw.height - 1, Math.max(0, Math.floor(py * d)))
        const off = (iy * raw.width + ix) * 4
        return [raw.data[off], raw.data[off + 1], raw.data[off + 2], raw.data[off + 3]]
      }
      const pts = ${JSON.stringify(samplePoints)}
      const out = {}
      for (const [k, pt] of Object.entries(pts)) out[k] = at(pt)
      return out
    })()`)

    // Compare against native Metal offscreen pixel oracle at 1x and 2x DPR.
    const metalScale = oracle?.scales?.[String(dpr)]
    if (metalScale) {
      const tol = { bg: 10, markerSel: 10, markerUnsel: 10, inspRow: 10, mapEdge: 12, tri: 14, selRing: 28, cubicMid: 28, quadMid: 28 }
      for (const [k, mRgba] of Object.entries(metalScale.rgba)) {
        const bRgba = pixels[k]
        const maxDiff = Math.max(Math.abs(bRgba[0] - mRgba[0]), Math.abs(bRgba[1] - mRgba[1]), Math.abs(bRgba[2] - mRgba[2]))
        assert.ok(maxDiff <= (tol[k] ?? 16), `${lane} dpr=${dpr} ${k} Metal oracle mismatch: browser=${JSON.stringify(bRgba)} metal=${JSON.stringify(mRgba)} diff=${maxDiff}`)
      }
    }
    // Sanity check color features at all DPRs (including 1.25x).
    assert.ok(pixels.tri[2] > pixels.bg[2] + 25, `dpr=${dpr} tri blue missing: ${JSON.stringify(pixels.tri)}`)
    assert.ok(pixels.selRing[0] > 180 && pixels.selRing[1] > 140 && pixels.selRing[2] < 80, `dpr=${dpr} yellow ring missing: ${JSON.stringify(pixels.selRing)}`)
    assert.ok(pixels.cubicMid[2] > pixels.bg[2] + 40 && pixels.cubicMid[1] > pixels.bg[1] + 40, `dpr=${dpr} cubic route missing: ${JSON.stringify(pixels.cubicMid)}`)
    assert.ok(pixels.quadMid[2] > pixels.bg[2] + 40 && pixels.quadMid[1] > pixels.bg[1] + 40, `dpr=${dpr} quad route missing: ${JSON.stringify(pixels.quadMid)}`)

    samplesByDpr[String(dpr)] = pixels
  }

  // Restore DPR=1 for deterministic interaction + 20-gesture latency benchmark.
  const beforeRestore = (await snap()).receipts
  await cdp('Emulation.setDeviceMetricsOverride', { width: 920, height: 700, deviceScaleFactor: 1, mobile: false })
  await delay(100)
  if ((await snap()).receipts === beforeRestore) await evaluate("window.dispatchEvent(new Event('resize'))")
  await ready(beforeRestore)

  const keyPress = async (key, code, vk = 0) => {
    await cdp('Input.dispatchKeyEvent', { type: 'keyDown', key, code, windowsVirtualKeyCode: vk })
    await cdp('Input.dispatchKeyEvent', { type: 'keyUp', key, code, windowsVirtualKeyCode: vk })
  }

  await cdp('Page.bringToFront')
  await keyPress('Tab', 'Tab', 9)
  await until(() => evaluate('document.hasFocus()'), 'document focus')
  await ready()

  // 1. Click marker S0-1 -> updates both map selection and inspector selection.
  await evaluate("document.querySelector('#access button[aria-label=\"S0-1\"]')?.click()")
  await until(async () => {
    const s = await snap()
    return s && s.words[7] === 2 && s.words[8] === 2 && s.counter.includes('at rest') ? s : null
  }, 'marker S0-1 selected')
  assert.equal(await evaluate("document.querySelector('#access button[aria-label=\"S0-1\"]')?.getAttribute('aria-selected')"), 'true')

  // 2. Inspector keyboard navigation (ArrowDown moves focus to row 2 without changing selection).
  const inspFocused = await evaluate(`(() => {
    const r = document.querySelector('#surface').getBoundingClientRect()
    const btns = [...document.querySelectorAll('#access button[aria-label="S0-0"]')].filter(b => b.getBoundingClientRect().x - r.x >= 640)
    if (!btns.length) return false
    btns[0].focus({ preventScroll: true })
    return document.activeElement === btns[0]
  })()`)
  assert.ok(inspFocused, 'inspector row S0-0 focused')
  await until(async () => (await snap()).words[15] === 1, 'inspector focused key 1')
  await keyPress('ArrowDown', 'ArrowDown', 40)
  await until(async () => {
    const s = await snap()
    return s && s.words[15] === 2 && s.counter.includes('at rest') ? s : null
  }, 'inspector ArrowDown focus 2')
  assert.equal((await snap()).words[7], 2, 'ArrowDown focus does not alter selection')

  // 3. Keyboard zoom (+, -, 0).
  await evaluate("document.querySelector('#surface').focus({ preventScroll: true })")
  const zoomBefore = (await snap()).receipts
  await keyPress('+', 'Equal', 187)
  await until(async () => {
    const s = await snap()
    return s && s.receipts > zoomBefore && s.words[13] === 2048 && s.counter.includes('at rest') ? s : null
  }, 'zoom 2x')
  await keyPress('-', 'Minus', 189)
  await until(async () => (await snap()).words[13] === 1024, 'zoom 1x')
  await keyPress('-', 'Minus', 189)
  await until(async () => (await snap()).words[13] === 512, 'zoom 0.5x')
  await keyPress('0', 'Digit0', 48)
  await until(async () => (await snap()).words[13] === 1024 && (await snap()).counter.includes('at rest'), 'zoom reset')

  // 4. 20 real pan/zoom gestures (observed end-to-end latency p95 <= 200ms).
  const gestureTimesMs = []
  const mapPoint = await evaluate("(() => { const r = document.querySelector('#surface').getBoundingClientRect(); return { x: Math.round(r.x + 320), y: Math.round(r.y + 200) } })()")
  await cdp('Input.dispatchMouseEvent', { type: 'mouseMoved', ...mapPoint })
  for (let i = 0; i < 20; i++) {
    const before = await snap()
    const t0 = performance.now()
    if (i % 5 === 4) {
      const zKey = i === 4 || i === 14 ? '+' : '-'
      const zCode = zKey === '+' ? 'Equal' : 'Minus'
      const zVk = zKey === '+' ? 187 : 189
      await keyPress(zKey, zCode, zVk)
    } else {
      const dx = (i % 2 === 0 ? 1 : -1) * 48 + 32
      const dy = (i % 3 === 0 ? 1 : -1) * 32 + 16
      await cdp('Input.dispatchMouseEvent', { type: 'mouseWheel', ...mapPoint, deltaX: dx, deltaY: dy })
    }
    await until(async () => {
      const s = await snap()
      return s && s.receipts > before.receipts && s.counter.includes('at rest') &&
        (s.words[11] !== before.words[11] || s.words[12] !== before.words[12] || s.words[13] !== before.words[13]) ? s : null
    }, `spatial gesture ${i}`)
    gestureTimesMs.push(performance.now() - t0)
  }
  const sorted = [...gestureTimesMs].sort((a, b) => a - b)
  const p95Ms = sorted[Math.ceil(sorted.length * 0.95) - 1]
  assert.ok(p95Ms <= 200, `20 pan/zoom gesture p95=${p95Ms.toFixed(2)}ms exceeds 200ms`)

  const settled = await snap()
  assert.ok(settled.peak <= 256 * 1024 * 1024, `peak memory ${settled.peak} > 256 MiB`)
  assert.ok(settled.peak - initialSnap.bytes <= 16 * 1024 * 1024, `memory growth ${settled.peak - initialSnap.bytes} > 16 MiB`)
  assert.ok(settled.counts[0] <= 128 && settled.counts[1] <= 512 && settled.counts[2] <= 256 && settled.counts[3] <= 512 && settled.counts[4] <= 128)

  // 5. Zero idle redraws.
  await delay(250)
  assert.equal((await snap()).steps, settled.steps, 'settled viewport must emit zero idle redraws')

  // 5b. Direct (sorted) multi-band tris + strokes regression through actual Canvas 2D / WebGPU renderer().
  await evaluate(`(async () => {
    const { renderer } = await import('./render.js')
    const {
      STRIDE, QUAD, STROKE, TRI, STROKE_KIND,
      STROKE_BAND_SHIFT, TRI_BAND_SHIFT, TRI_SHARP_AB, TRI_SHARP_BC, TRI_SHARP_CA, NO_CLIP,
    } = await import('./abi.js')
    const c = document.createElement('canvas')
    c.id = 'direct-multiband-test'
    c.width = 128
    c.height = 64
    c.style.cssText = 'position:fixed;left:0;top:0;width:128px;height:64px;z-index:9999;pointer-events:none'
    document.body.appendChild(c)
    const [kind, draw, destroy] = await renderer(c, err => { window.__mbErr = err }, null, ${gpu})
    const q = new Uint8Array(STRIDE.quad)
    const qv = new DataView(q.buffer)
    qv.setFloat32(QUAD.rect, 0, true); qv.setFloat32(QUAD.rect + 4, 0, true)
    qv.setFloat32(QUAD.rect + 8, 128, true); qv.setFloat32(QUAD.rect + 12, 64, true)
    qv.setFloat32(QUAD.clip, 0, true); qv.setFloat32(QUAD.clip + 4, 0, true)
    qv.setFloat32(QUAD.clip + 8, 128, true); qv.setFloat32(QUAD.clip + 12, 64, true)
    qv.setUint16(QUAD.fill + 6, 0x3c00, true)

    const tris = new Uint8Array(2 * STRIDE.tri)
    const tv = new DataView(tris.buffer)
    const setHalf4 = (dv, off, a, b, c0, d0) => {
      dv.setUint16(off, a, true); dv.setUint16(off + 2, b, true)
      dv.setUint16(off + 4, c0, true); dv.setUint16(off + 6, d0, true)
    }
    const sharp = TRI_SHARP_AB | TRI_SHARP_BC | TRI_SHARP_CA
    // Tri 0 (band 0): green (4,4)-(28,4)-(16,56)
    tv.setFloat32(TRI.a, 4, true); tv.setFloat32(TRI.a + 4, 4, true)
    tv.setFloat32(TRI.b, 28, true); tv.setFloat32(TRI.b + 4, 4, true)
    tv.setFloat32(TRI.c, 16, true); tv.setFloat32(TRI.c + 4, 56, true)
    setHalf4(tv, TRI.inkA, 0, 0x3c00, 0, 0x3c00)
    setHalf4(tv, TRI.inkB, 0, 0x3c00, 0, 0x3c00)
    setHalf4(tv, TRI.inkC, 0, 0x3c00, 0, 0x3c00)
    tv.setUint32(TRI.meta, NO_CLIP, true); tv.setUint32(TRI.meta + 4, sharp, true)
    // Tri 1 (band 1): red (32,6)-(64,6)-(48,58)
    const t1 = STRIDE.tri
    tv.setFloat32(t1 + TRI.a, 32, true); tv.setFloat32(t1 + TRI.a + 4, 6, true)
    tv.setFloat32(t1 + TRI.b, 64, true); tv.setFloat32(t1 + TRI.b + 4, 6, true)
    tv.setFloat32(t1 + TRI.c, 48, true); tv.setFloat32(t1 + TRI.c + 4, 58, true)
    setHalf4(tv, t1 + TRI.inkA, 0x3c00, 0, 0, 0x3c00)
    setHalf4(tv, t1 + TRI.inkB, 0x3c00, 0, 0, 0x3c00)
    setHalf4(tv, t1 + TRI.inkC, 0x3c00, 0, 0, 0x3c00)
    tv.setUint32(t1 + TRI.meta, NO_CLIP, true); tv.setUint32(t1 + TRI.meta + 4, sharp | (1 << TRI_BAND_SHIFT), true)

    const strokes = new Uint8Array(3 * STRIDE.stroke)
    const sv = new DataView(strokes.buffer)
    const putLine = (idx, x0, y0, x1, y1, hw, len, r, g, b, band) => {
      const o = idx * STRIDE.stroke
      sv.setFloat32(o + STROKE.ctrl, x0, true); sv.setFloat32(o + STROKE.ctrl + 4, y0, true)
      sv.setFloat32(o + STROKE.ctrl + 8, (x0 + x1) * 0.5, true); sv.setFloat32(o + STROKE.ctrl + 12, (y0 + y1) * 0.5, true)
      sv.setFloat32(o + STROKE.endW, x1, true); sv.setFloat32(o + STROKE.endW + 4, y1, true)
      sv.setFloat32(o + STROKE.endW + 8, hw, true); sv.setFloat32(o + STROKE.endW + 12, len, true)
      setHalf4(sv, o + STROKE.arc, 0, 0x3c00, 0, 0)
      setHalf4(sv, o + STROKE.ink, r, g, b, 0x3c00)
      sv.setUint32(o + STROKE.meta, NO_CLIP, true)
      sv.setUint32(o + STROKE.meta + 8, band << STROKE_BAND_SHIFT, true)
      sv.setUint32(o + STROKE.meta + 12, STROKE_KIND.line, true)
    }
    putLine(0, 34, 20, 116, 20, 4, 82, 0, 0, 0x3c00, 0)      // Stroke 0 (band 0): blue
    putLine(1, 72, 44, 116, 44, 4, 44, 0, 0x3c00, 0x3c00, 1) // Stroke 1 (band 1): cyan
    putLine(2, 6, 32, 26, 32, 4, 20, 0x3c00, 0, 0x3c00, 1)   // Stroke 2 (band 1): magenta over Tri 0

    draw({
      quads: q, count: 1, tris, triCount: 2, strokes, strokeCount: 3,
      clips: new Uint8Array(0), clipCount: 0, runs: [], controls: [],
      bg: [0, 0, 0, 1],
    }, 128, 64, 1)
    await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))
    window.__mbDestroy = () => { destroy(); c.remove() }
    window.__mbKind = kind
  })()`)
  assert.equal(await evaluate('window.__mbErr ?? null'), null, 'direct multi-band renderer error')
  const mbShot = await cdp('Page.captureScreenshot', { format: 'png', fromSurface: true })
  const directMultiBand = await evaluate(`(async () => {
    const img = await createImageBitmap(await (await fetch('data:image/png;base64,${mbShot.data}')).blob())
    const oc = new OffscreenCanvas(img.width, img.height)
    const ctx = oc.getContext('2d')
    ctx.drawImage(img, 0, 0)
    const raw = ctx.getImageData(0, 0, 128, 64)
    const px = (x, y) => {
      const o = (y * raw.width + x) * 4
      return [raw.data[o], raw.data[o + 1], raw.data[o + 2], raw.data[o + 3]]
    }
    const res = {
      triB0: px(16, 16),
      triB1: px(48, 40),
      strokeB0: px(94, 20),
      strokeB1: px(94, 44),
      tri1OverStroke0: px(48, 20),
      stroke2OverTri0: px(16, 32),
    }
    window.__mbDestroy()
    return res
  })()`)
  assert.ok(directMultiBand.triB0[1] >= 245 && directMultiBand.triB0[0] <= 10 && directMultiBand.triB0[2] <= 10, `triB0 not green: ${JSON.stringify(directMultiBand.triB0)}`)
  assert.ok(directMultiBand.triB1[0] >= 245 && directMultiBand.triB1[1] <= 10 && directMultiBand.triB1[2] <= 10, `triB1 not red: ${JSON.stringify(directMultiBand.triB1)}`)
  assert.ok(directMultiBand.strokeB0[2] >= 245 && directMultiBand.strokeB0[0] <= 10 && directMultiBand.strokeB0[1] <= 10, `strokeB0 not blue: ${JSON.stringify(directMultiBand.strokeB0)}`)
  assert.ok(directMultiBand.strokeB1[1] >= 245 && directMultiBand.strokeB1[2] >= 245 && directMultiBand.strokeB1[0] <= 10, `strokeB1 not cyan: ${JSON.stringify(directMultiBand.strokeB1)}`)
  assert.ok(directMultiBand.tri1OverStroke0[0] >= 245 && directMultiBand.tri1OverStroke0[1] <= 10 && directMultiBand.tri1OverStroke0[2] <= 10, `tri1OverStroke0 not red: ${JSON.stringify(directMultiBand.tri1OverStroke0)}`)
  assert.ok(directMultiBand.stroke2OverTri0[0] >= 245 && directMultiBand.stroke2OverTri0[2] >= 245 && directMultiBand.stroke2OverTri0[1] <= 10, `stroke2OverTri0 not magenta: ${JSON.stringify(directMultiBand.stroke2OverTri0)}`)

  // 6. Real device loss (WebGPU) / pagehide cancellation (Canvas 2D).
  if (gpu) {
    await evaluate('window.testDevice.destroy()')
    await until(() => evaluate("document.querySelector('#status')?.textContent.includes('unavailable') && document.querySelectorAll('#access button').length === 0"), 'WebGPU device loss retirement')
  } else {
    await evaluate("window.dispatchEvent(new PageTransitionEvent('pagehide', { persisted: false }))")
    assert.equal(await evaluate("document.querySelectorAll('#access button').length"), 0, 'pagehide clears controls')
  }

  console.log(JSON.stringify({
    lane,
    adapter: settled.adapter,
    samplesByDpr,
    directMultiBand,
    gestureTimesMs,
    p95Ms,
    initialMemoryBytes: initialSnap.bytes,
    peakMemoryBytes: settled.peak,
    memoryGrowthBytes: settled.peak - initialSnap.bytes,
    maxCounts: settled.counts,
    idleStepsDelta: 0,
    browserComposed: true,
    physicalScanout: false,
  }))
}
