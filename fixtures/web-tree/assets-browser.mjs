import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { createServer } from 'node:http'
import { open, readFile, mkdtemp } from 'node:fs/promises'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { setTimeout as delay } from 'node:timers/promises'

const [dir, chrome, evidence, lane = "canvas"] = process.argv.slice(2)
assert.ok(["canvas","gpu"].includes(lane))
const files = new Set(['index.html','parity.html','abi.js','editor.js','host.js','render.js','surface.wasm','trap.js','ui.wgsl','view.txt','window.js'])
const mime = { '.js': 'text/javascript', '.html': 'text/html', '.wasm': 'application/wasm', '.wgsl': 'text/plain', '.txt': 'text/plain' }
const server = createServer(async (req, res) => {
  const path = new URL(req.url, 'http://127.0.0.1').pathname
  const name = path === '/' ? 'index.html' : path.slice(1)
  if (name === 'asset-test.html') { res.writeHead(200,{'Content-Type':'text/html'}).end('<!doctype html><meta charset=utf-8><canvas id=back width=380 height=160></canvas>'); return }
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
  child = spawn(chrome, ['--headless=new', ...((lane === 'gpu'||lane==='fallback') ? ['--enable-unsafe-webgpu'] : ['--disable-gpu']),'--disable-background-networking','--disable-component-update','--disable-sync','--no-first-run','--no-default-browser-check','--disable-extensions','--metrics-recording-only','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE localhost, EXCLUDE 127.0.0.1','--no-proxy-server','--remote-debugging-port=0','--remote-debugging-address=127.0.0.1','--user-data-dir='+profile,'--window-size=900,700','about:blank'], { stdio: ['ignore', log.fd, log.fd] })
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

  const root=fileURLToPath(new URL('../..',import.meta.url))
  const literal=async(path,name)=>{
    const src=await readFile(join(root,path),'utf8')
    const row=src.split('\n').find(v=>v.startsWith(`fn ${name}()`));assert.ok(row)
    return [...row.matchAll(/(\d+)u8/g)].map(v=>Number(v[1]))
  }
  const fixture={
    png:[...await readFile(join(root,'fixtures/static-assets/fixture.png'))],
    gif:await literal('fixtures/gif-assets/fixture.blood','gif'),
    apng:await literal('fixtures/apng-assets/fixture.blood','apng'),
    webp:await literal('fixtures/webp-assets/fixture.blood','lossless'),
    svg:[...new TextEncoder().encode("<svg width='2' height='2'><rect x='0' y='0' width='1' height='2' fill='#ff0000'/><rect x='1' y='1' width='1' height='1' fill='#0000ff'/></svg>")],
    motion:[...new TextEncoder().encode("<svg width='8' height='8'><rect id='1' x='1' y='1' width='2' height='2' fill='#ff0000'/></svg>")],
    script:[...new TextEncoder().encode("<svg width='2' height='2'><script/></svg>")],
  }
  await cdp('Page.enable')
  if(lane==='gpu') await cdp('Page.addScriptToEvaluateOnNewDocument',{source:`window.gpuErrors=[];if(navigator.gpu){const original=navigator.gpu.requestAdapter.bind(navigator.gpu);navigator.gpu.requestAdapter=async(...a)=>{const adapter=await original(...a);if(adapter){window.adapterInfo={architecture:adapter.info.architecture,isFallbackAdapter:adapter.info.isFallbackAdapter};const request=adapter.requestDevice.bind(adapter);adapter.requestDevice=async(...b)=>{const d=await request(...b);d.addEventListener('uncapturederror',ev=>gpuErrors.push(ev.error.message));window.testDevice=d;return d}}return adapter}}`})
  await cdp('Page.navigate',{url:`http://127.0.0.1:${server.address().port}/asset-test.html`})
  await until(()=>evaluate("!!document.querySelector('#back')"),'private asset canvas')
  const result=await evaluate(`(async()=>{
    const {openWindow}=await import('./window.js');const {renderer}=await import('./render.js');const bytes=await (await fetch('surface.wasm')).arrayBuffer();
    const [backend,draw,destroy]=await renderer(document.querySelector('#back'),e=>{throw e},null,${lane==='gpu'});
    let f=null, last=null, calls=0, rendered=null;const u=await openWindow(bytes,380,160,false,frame=>{f=frame;draw(frame,380,160,1);calls++;last=frame.asset?{pixels:[...frame.asset.pixels],rect:[0,1,2,3].map(i=>new DataView(frame.images.buffer,frame.images.byteOffset,64).getFloat32(i*4,true)),gen:frame.asset.gen,w:frame.asset.w,h:frame.asset.h}:null;rendered=last?snapshot():null});
    const F=${JSON.stringify(fixture)};const tests=[];let g=0, now=0;
    const check=(condition,label)=>{if(!condition)throw Error(label)};
    const eq=(a,b)=>JSON.stringify(a)===JSON.stringify(b);
    const snapshot=()=>{const c=document.querySelector('#back'),snap=new OffscreenCanvas(c.width,c.height),ctx=snap.getContext('2d');ctx.drawImage(c,0,0);const [x,y,w,h]=last.rect;const colors=[];for(let yy=0;yy<last.h;yy++)for(let xx=0;xx<last.w;xx++){colors.push(...ctx.getImageData(Math.floor(x+(xx+.5)*w/last.w),Math.floor(y+(yy+.5)*h/last.h),1,1).data)}return colors};
    const sample=async()=>rendered;
    const verify=async(label,expected)=>{check(last&&eq(last.pixels,expected),label+' CPU expected '+expected+' got '+JSON.stringify(last));const rendered=await sample();for(let i=0;i<expected.length;i+=4){const a=expected[i+3];check(Math.abs(rendered[i+3]-a)<=2,label+' alpha '+rendered+' != '+expected);if(a>0)check([0,1,2].every(k=>Math.abs(rendered[i+k]-expected[i+k])<=2),label+' opaque '+rendered+' != '+expected)}tests.push({label,gen:last.gen,expected,rendered});};
    const request=(kind,w,h,data)=>{check(u.assetRequest(++g,kind,w,h,new Uint8Array(data))===1,'request '+kind);u.step(now);u.step(now)};
    const forward=(n)=>{now+=n;u.step(now);u.step(now)};
    const R=[255,0,0,255],G=[0,255,0,255],B=[0,0,255,255],T=[0,0,0,0];
    try{
      u.step(now);
      request(1,2,2,F.png);await verify('PNG straight alpha',[...R,0,255,0,128,...B,...T]);check(f.wakeup.kind==='idle','static idle');
      request(2,2,2,F.svg);await verify('SVG strict rects',[...R,...T,...R,...B]);
      request(3,3,1,F.gif);await verify('GIF poster',[...R,...R,...T]);forward(20);await verify('GIF frame/disposal',[...R,...G,...B]);forward(20);await verify('GIF previous restore',[...R,...G,...T]);forward(70);await verify('GIF clean loop restart',[...R,...R,...T]);
      request(4,3,1,F.apng);await verify('APNG poster',[...R,...R,...T]);forward(334);await verify('APNG OVER alpha',[...R,127,0,128,255,...G]);forward(10);await verify('APNG PREVIOUS/SOURCE',[...G,...T,...T]);
      request(5,4,2,F.webp);await verify('WebP lossless poster',[...R,...R,...R,...R,...R,...R,...R,...R]);forward(20);const Y=[127,128,0,255];await verify('WebP alpha composite',[...R,...R,...Y,...Y,...R,...R,...Y,...Y]);
      const motion=(x)=>Array.from({length:64},(_,i)=>{const xx=i%8,yy=Math.floor(i/8);return xx>=x&&xx<x+2&&yy>=1&&yy<3?R:T}).flat();
      request(6,8,8,F.motion);await verify('SVG motion typed poster',motion(1));forward(50);await verify('SVG motion halfway',motion(3));forward(50);await verify('SVG motion end freeze',motion(5));check(f.wakeup.kind==='idle','finite idle');
      request(3,3,1,F.gif);forward(20);check(u.assetPolicy(now,false,false),'hide policy');u.step(now);check(last===null&&f.wakeup.kind==='idle','hidden no asset/demand');now+=500;u.step(now);check(u.assetPolicy(now,true,false),'show policy');u.step(now);u.step(now);await verify('hidden elapsed frozen',[...R,...G,...B]);
      check(u.assetPolicy(now,true,true),'reduced policy');u.step(now);u.step(now);await verify('reduced poster',[...R,...R,...T]);check(f.wakeup.kind==='idle','reduced idle');check(u.assetPolicy(now,true,false),'normal policy');u.step(now);u.step(now);await verify('resume preserves elapsed',[...R,...G,...B]);
      check(u.assetRequest(++g,1,2,2,new Uint8Array(F.png))===1,'prepare old');u.step(now);check(last===null,'old preparing, no pixels');check(u.assetRequest(++g,2,2,2,new Uint8Array(F.svg))===1,'replace pending');u.step(now);check(last===null,'stale completion refused');u.step(now);await verify('replacement exact generation',[...R,...T,...R,...B]);check(last.gen===g,'latest only');
      check(u.assetRequest(g-1,1,2,2,new Uint8Array(F.png))===0,'old generation refused');
      request(2,2,2,F.script);check(last===null&&f.assetStatus===2&&f.wakeup.kind==='idle','script unsupported typed rejection');
      request(1,2,2,F.png.slice(0,10));check(last===null&&f.assetStatus===3,'malformed typed rejection');
      check(u.assetRequest(++g,2,2,2,new Uint8Array(65537))===4,'encoded input budget rejection');u.step(now);check(last===null&&f.assetStatus===4,'oversized source retired');
      check(u.assetRequest(++g,2,257,1,new Uint8Array(F.svg))===4,'extent budget rejection');u.step(now);check(last===null&&f.assetStatus===4,'extent rejected before allocation');
      request(2,2,2,F.svg);const memoryBefore=f.memoryBytes;let peak=f.memoryBytes;
      for(let i=0;i<32;i++){request(2,2,2,F.svg);peak=Math.max(peak,f.memoryBytes)}
      check(peak-memoryBefore<=8*65536,'repeated bounded transfers grew unexpectedly');
      check(last.gen===g,'final generation exact');
      check(u.assetRequest(++g,0,0,0)===1,'remove');u.step(now);check(last===null&&f.assetStatus===0,'retire texture');
      u.close();let refused=false;try{u.assetRequest(++g,1,2,2,new Uint8Array(F.png))}catch{refused=true}check(refused,'closed surface refuses');
      return {backend,tests,calls,memoryBefore,peak,budgetNegativeControls:4,adapter:window.adapterInfo??null,gpuErrors:window.gpuErrors??[],browserComposed:true,physicalScanout:false};
    }finally{u.close();destroy()}
  })()`)
  assert.equal(result.backend,lane==='gpu'?'WebGPU':'Canvas 2D')
  if(lane==='gpu')assert.ok(result.adapter&&!result.adapter.isFallbackAdapter)
  assert.deepEqual(result.gpuErrors,[])
  console.log(JSON.stringify(result))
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
