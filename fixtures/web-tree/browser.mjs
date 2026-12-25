import assert from 'node:assert/strict'
import {runRouting} from './browser-routing.mjs'
import {checkEnvironment} from './browser-environment.mjs'
import {checkAssetHost} from './browser-asset-host.mjs'
import {checkEditor} from './browser-editor.mjs'
import {checkSemantics} from './browser-semantics.mjs'
import {checkManaged} from './browser-managed.mjs'
import {checkDashboard} from './browser-dashboard.mjs'
import {checkSpatial} from './browser-spatial.mjs'
import { spawn } from 'node:child_process'
import { createServer } from 'node:http'
import { open, readFile, mkdtemp } from 'node:fs/promises'
import { join } from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'

const [dir, chrome, evidence, lane = "legacy", oraclePath = null] = process.argv.slice(2)
const parity = ["canvas","gpu","fallback"].includes(lane)
assert.ok(["legacy","canvas","gpu","fallback","routing","routing-gpu","environment","environment-gpu","asset-host","asset-host-gpu","editor","editor-gpu","semantics","semantics-gpu","managed","managed-gpu","dashboard","dashboard-gpu","spatial","spatial-gpu"].includes(lane))
const files = new Set(['index.html','parity.html','routing.html','editor.html','semantics.html','managed.html','dashboard.html','spatial.html','asset-host.html','fixture.gif','abi.js','editor.js','host.js','render.js','surface.wasm','trap.js','ui.wgsl','view.txt','window.js'])
const mime = { '.js': 'text/javascript', '.html': 'text/html', '.wasm': 'application/wasm', '.wgsl': 'text/plain', '.txt': 'text/plain', '.gif':'image/gif' }
const server = createServer(async (req, res) => {
  const path = new URL(req.url, 'http://127.0.0.1').pathname
  const name = path === '/' ? 'index.html' : path.slice(1)
  if (!files.has(name)) { res.writeHead(404).end(); return }
  try { res.writeHead(200, { 'Content-Type': mime[name.slice(name.lastIndexOf('.'))] }); res.end(await readFile(join(dir, name))) }
  catch { res.writeHead(500).end() }
})
await new Promise((ok, no) => { server.once('error', no); server.listen(0, '127.0.0.1', ok) })
const profile = await mkdtemp(join(evidence, 'chrome-profile.'))
const log = await open(join(evidence, 'chrome.log'), 'w')
let child, socket
async function until(fn, label, timeout = 15000) {
  const end = Date.now() + timeout
  while (Date.now() < end) { try { const value = await fn(); if (value) return value } catch {} await delay(50) }
  throw Error('Timed out: ' + label)
}
try {
  child = spawn(chrome, ['--headless=new', ...((lane === 'gpu'||lane==='fallback'||lane==='routing-gpu'||lane==='environment-gpu'||lane==='asset-host-gpu'||lane==='editor-gpu'||lane==='semantics-gpu'||lane==='managed-gpu'||lane==='dashboard-gpu'||lane==='spatial-gpu') ? ['--enable-unsafe-webgpu'] : ['--disable-gpu']),'--disable-background-networking','--disable-component-update','--disable-sync','--no-first-run','--no-default-browser-check','--disable-extensions','--metrics-recording-only','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE localhost, EXCLUDE 127.0.0.1','--no-proxy-server','--remote-debugging-port=0','--remote-debugging-address=127.0.0.1','--user-data-dir='+profile,'--window-size=900,700','about:blank'], { stdio: ['ignore', log.fd, log.fd] })
  const port = await until(async () => +(await readFile(join(profile, 'DevToolsActivePort'), 'utf8')).split('\n')[0], 'Chrome launch')
  const list = (await (await fetch('http://127.0.0.1:'+port+'/json/list')).json()).filter(t => t.type === 'page')
  assert.equal(list.length, 1)
  assert.equal(list[0].url, 'about:blank')
  socket = new WebSocket(list[0].webSocketDebuggerUrl)
  await new Promise((ok, no) => { socket.onopen = ok; socket.onerror = no })
  let serial = 0
  const pending = new Map()
  socket.onmessage = e => { const m = JSON.parse(e.data); if (pending.has(m.id)) { const cb = pending.get(m.id); pending.delete(m.id); cb(m) } }
  async function cdp(method, params = {}) {
    const id = ++serial
    let timer
    const answer = await new Promise((ok, no) => {
      timer = setTimeout(() => { pending.delete(id); no(Error('CDP timeout: '+method)) }, 10000)
      pending.set(id, ok)
      socket.send(JSON.stringify({id, method, params}))
    }).finally(() => clearTimeout(timer))
    assert.ok(!answer.error, JSON.stringify(answer.error))
    return answer.result
  }
  async function evaluate(expression) {
    const r = await cdp('Runtime.evaluate', {expression, returnByValue:true, awaitPromise:true})
    assert.ok(!r.exceptionDetails, JSON.stringify(r.exceptionDetails))
    return r.result.value
  }
  if (["semantics","semantics-gpu"].includes(lane)) {
    await checkSemantics({cdp,evaluate,until,url:"http://127.0.0.1:"+server.address().port,lane,target:list[0].id})
  } else if (["spatial","spatial-gpu"].includes(lane)) {
    await checkSpatial({cdp,evaluate,until,url:"http://127.0.0.1:"+server.address().port,lane,oraclePath})
  } else if (["dashboard","dashboard-gpu"].includes(lane)) {
    await checkDashboard({cdp,evaluate,until,url:"http://127.0.0.1:"+server.address().port,lane,target:list[0].id})
  } else if (["managed","managed-gpu"].includes(lane)) {
    await checkManaged({cdp,evaluate,until,url:"http://127.0.0.1:"+server.address().port,lane,target:list[0].id})
  } else if (["editor","editor-gpu"].includes(lane)) {
    await checkEditor({cdp,evaluate,until,url:"http://127.0.0.1:"+server.address().port,lane,target:list[0].id})
  } else if (["asset-host","asset-host-gpu"].includes(lane)) {
    await checkAssetHost({cdp,evaluate,until,url:"http://127.0.0.1:"+server.address().port,lane,target:list[0].id})
  } else if (["environment","environment-gpu"].includes(lane)) {
    await checkEnvironment({cdp,evaluate,until,url:"http://127.0.0.1:"+server.address().port,lane,dir,target:list[0].id})
  } else if (parity) {
    await cdp('Page.enable')
    if (lane === 'gpu') await cdp('Page.addScriptToEvaluateOnNewDocument',{source:`if(navigator.gpu){const original=navigator.gpu.requestAdapter.bind(navigator.gpu);navigator.gpu.requestAdapter=async (...a)=>{const adapter=await original(...a);if(adapter){const request=adapter.requestDevice.bind(adapter);adapter.requestDevice=async (...b)=>{const d=await request(...b);window.testDevice=d;window.testAdapter={vendor:adapter.info.vendor,architecture:adapter.info.architecture,device:adapter.info.device,description:adapter.info.description,isFallbackAdapter:adapter.info.isFallbackAdapter};return d}}return adapter}}`})
    if (lane === 'fallback') await cdp('Page.addScriptToEvaluateOnNewDocument',{source:`if(navigator.gpu){navigator.gpu.requestAdapter=async()=>{window.testFallback=true;return null}}`})
    const result = []
    for (const dpr of [1, 1.25, 2]) {
      for (const width of [420, 800]) {
        await cdp('Emulation.setDeviceMetricsOverride',{width,height:700,deviceScaleFactor:dpr,mobile:false})
        if (width===420) await cdp('Page.navigate',{url:`http://127.0.0.1:${server.address().port}/parity.html?backend=${lane==='fallback'?'gpu':lane}`})
        try { await until(()=>evaluate("document.querySelector('#status')?.textContent.includes('Vein / Blood Wasm') && document.querySelectorAll('#access button').length===2 && document.querySelector('#counter')?.textContent.includes('at rest')"),'parity ready') }
        catch (err) { console.error(await evaluate('document.body.innerText')); throw err }
        await until(()=>evaluate(`document.querySelector('#surface')?.clientWidth===${width===420?396:488} && document.querySelector('#back').width===${Math.round((width===420?396:488)*dpr)}`),'resize composed');
        await delay(100)
        const sample = await evaluate(`(async()=>{
          const b=document.querySelector('#surface'), rect=b.getBoundingClientRect(), status=document.querySelector('#status').textContent;
          const geometry=[...document.querySelectorAll('#access button')].map(n=>{const r=n.getBoundingClientRect();return [n.dataset.id,n.ariaLabel,r.x-rect.x,r.y-rect.y,r.width,r.height]});
          const can=[...b.querySelectorAll('canvas')].map(c=>[c.id,c.width,c.height]);
          // Independently extract the same retained module's frozen, validated frame data.
          const {openWindow}=await import('./window.js');const wasm=await (await fetch('surface.wasm')).arrayBuffer();
          let oracle;const u=await openWindow(wasm,b.clientWidth,b.clientHeight,true,frame=>{oracle={runs:frame.runs.map(r=>[r.text,r.x,r.y,r.w,r.h,!!r.overlay]),clips:[...frame.clips],quads:[...frame.quads],ctrl:frame.controls.map(c=>[c.id.toString(16),c.name,...c.rect])}});u.step(0);u.close();
          const inkCount=(id,y,h)=>{const c=document.querySelector(id),ctx=c.getContext('2d'),data=ctx.getImageData(0,Math.round(y*devicePixelRatio),c.width,Math.round(h*devicePixelRatio)).data;let count=0;for(let i=3;i<data.length;i+=4)if(data[i]>0)count++;return count};
          const ink={base:inkCount('#labels',84,16),responsive:inkCount('#labels',164,16),overlay:inkCount('#overlay-labels',140,16)};
          return {status,geometry,can,ink,dpr:devicePixelRatio,width:b.clientWidth,height:b.clientHeight,rect:{x:rect.x,y:rect.y,width:rect.width,height:rect.height},oracle,adapter:window.testAdapter??null,fallthrough:window.testFallback===true};
        })()`)
        assert.equal(sample.dpr,dpr)
        if(lane==='gpu') assert.ok(sample.adapter,'missing real adapter metadata')
        if(lane==='fallback') assert.ok(sample.fallthrough,'adapter failure injection not reached')
        assert.equal(sample.status,`Vein / Blood Wasm / ${lane==='gpu'?'WebGPU':'Canvas 2D'}`)
        assert.deepEqual(sample.geometry.map(([id,name,...r])=>[id,name,...r]),sample.oracle.ctrl)
        assert.ok(sample.can.every(c=>c[1]===Math.round(sample.width*dpr)&&c[2]===Math.round(sample.height*dpr)))
        assert.equal(sample.oracle.runs.some(r=>r[0] === (sample.width>=450?'Expanded intrinsic text':'Compact')),true)
        assert.equal(sample.oracle.runs.some(r=>r[0]==='Overlay'&&r[5]),true)
        assert.ok(sample.oracle.clips.length>0)
        assert.ok(Object.values(sample.ink).every(n=>n>20),JSON.stringify(sample.ink))
        const screenshot=await cdp('Page.captureScreenshot',{format:'png',fromSurface:true})
        const pixels=await evaluate(`(async()=>{const img=await createImageBitmap(await(await fetch('data:image/png;base64,${screenshot.data}')).blob());const c=new OffscreenCanvas(img.width,img.height);const ctx=c.getContext('2d');ctx.drawImage(img,0,0);const r=${JSON.stringify(sample.rect)},d=${dpr};const raw=ctx.getImageData(Math.round(r.x*d),Math.round(r.y*d),Math.round(r.width*d),Math.round(r.height*d));const n={blue:0,green:0,orange:0};for(let i=0;i<raw.data.length;i+=4){const [r,g,b]=raw.data.subarray(i,i+3);if(r<20&&g>45&&g<95&&b>235)n.blue++;if(r<20&&g>180&&g<225&&b>80&&b<125)n.green++;if(r>235&&g>45&&g<95&&b<20)n.orange++;}const at=(x,y)=>Array.from(raw.data.subarray((Math.floor(y*d)*raw.width+Math.floor(x*d))*4,(Math.floor(y*d)*raw.width+Math.floor(x*d))*4+3));const points={corner:at(1,101),green:at(40,120),blue:at(120,120),overlay:at(55,159),outside:at(161,120),clear:at(180,120)};return {n,points}})()`)
        assert.ok(Object.values(pixels.n).every(n=>n>100*dpr*dpr),JSON.stringify(pixels))
        const near=(a,b)=>a.every((v,i)=>Math.abs(v-b[i])<=12)
        assert.ok(near(pixels.points.green,[0,204,102])&&near(pixels.points.blue,[0,68,255])&&near(pixels.points.overlay,[255,68,0]),JSON.stringify(pixels.points))
        assert.ok(near(pixels.points.corner,pixels.points.clear)&&near(pixels.points.outside,pixels.points.clear),JSON.stringify(pixels.points))
        result.push({...sample,pixels})
        if(width===800) {
        if(lane==='gpu') {
          await evaluate("window.testDevice.destroy()")
          await until(()=>evaluate("document.querySelector('#status').textContent.includes('unavailable') && document.querySelectorAll('#access button').length===0"),'real GPU device loss retirement')
        }
        await evaluate("window.dispatchEvent(new PageTransitionEvent('pagehide',{persisted:false}))")
        assert.equal(await evaluate("document.querySelectorAll('#access button').length"),0)
        }
      }
    }
    console.log(JSON.stringify({lane,result,browserComposed:true,physicalScanout:false}))
  } else if (lane === 'routing' || lane === 'routing-gpu') {
    await runRouting({lane,server,cdp,evaluate,until,list})
  } else {
  await cdp('Page.navigate', {url:'http://127.0.0.1:'+server.address().port+'/'})
  try { await until(() => evaluate("document.querySelectorAll('#access button').length === 2 && document.querySelector('#counter').textContent.includes('at rest')"), 'two buttons, idle') }
  catch (err) { console.error(await evaluate("document.body.innerText")); throw err }
  const rows = () => evaluate("[...document.querySelectorAll('#access button')].map(b=>({id:b.dataset.id,name:b.ariaLabel,y:b.getBoundingClientRect().y}))")
  const before = await rows()
  assert.equal(before.length,2)
  assert.match(before[0].name,/Alpha/)
  assert.match(before[1].name,/Beta/)
  const renderer = await evaluate("document.querySelector('#status').textContent")
  assert.match(renderer,/Canvas 2D/)
  const painted = await evaluate("(()=>{const c=document.querySelector('#back'); const ctx=c.getContext('2d'); return !!ctx && ctx.getImageData(0,0,c.width,c.height).data.some((v,i)=>i%4===3&&v>0)})()")
  assert.equal(painted,true)
  const labelsPainted=await evaluate("(()=>{const c=document.querySelector('#labels');const ctx=c.getContext('2d');return !!ctx && ctx.getImageData(0,0,c.width,c.height).data.some((v,i)=>i%4===3&&v>0)})()")
  assert.equal(labelsPainted,true)
  await evaluate("window.savedAlpha=document.querySelector('#access button')")
  const point = await evaluate("(()=>{const r=window.savedAlpha.getBoundingClientRect();return {x:r.x+r.width/2,y:r.y+r.height/2}})()")
  await cdp('Input.dispatchMouseEvent',{type:'mouseMoved',...point})
  await cdp('Input.dispatchMouseEvent',{type:'mousePressed',button:'left',clickCount:1,...point})
  await cdp('Input.dispatchMouseEvent',{type:'mouseReleased',button:'left',clickCount:1,...point})
  await until(async()=> (await rows())[0].id===before[1].id,'real pointer reorder')
  const reordered=await rows()
  assert.equal(reordered[1].id,before[0].id)
  assert.equal(await evaluate("window.savedAlpha === document.querySelectorAll('#access button')[1]"),true)
  // DOM click from the same keyed semantic node. Exactly one action swaps it back.
  await evaluate("window.savedAlpha.click()")
  await until(async()=> (await rows())[0].id===before[0].id,'semantic action reorder')
  const counter=await evaluate("document.querySelector('#counter').textContent")
  await delay(350)
  assert.equal(await evaluate("document.querySelector('#counter').textContent"),counter)
  const after=await rows()
  await evaluate("window.dispatchEvent(new PageTransitionEvent('pagehide',{persisted:false}))")
  assert.equal(await evaluate("document.querySelectorAll('#access button').length"),0)
  await evaluate("window.savedAlpha.click()")
  assert.equal(await evaluate("document.querySelectorAll('#access button').length"),0)
  console.log(JSON.stringify({renderer,painted,labelsPainted,before,reordered,after,stableNode:true,idle:counter,closed:true,browserComposed:true,physicalScanout:false}))

  }
} finally {
  socket?.close()
  const alive = () => child && child.exitCode === null && child.signalCode === null
  try {
    if (alive()) {
      const exited = new Promise(ok => child.once('exit', ok))
      child.kill('SIGTERM')
      await Promise.race([exited, delay(2000)])
      if (alive()) { child.kill('SIGKILL'); await Promise.race([exited, delay(2000)]) }
      assert.ok(!alive(), 'private Chrome did not exit')
    }
  } finally {
    await log.close()
    server.closeAllConnections()
    await new Promise(ok => server.close(ok))
  }
}
