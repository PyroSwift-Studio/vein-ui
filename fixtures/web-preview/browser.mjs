import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { createServer } from 'node:http'
import { open, readFile, mkdtemp } from 'node:fs/promises'
import { join } from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'

const [dir, chrome, evidence] = process.argv.slice(2)
const files = new Set(['index.html','abi.js','editor.js','host.js','render.js','surface.wasm','trap.js','ui.wgsl','view.txt','window.js'])
const mime = { '.js': 'text/javascript', '.html': 'text/html', '.wasm': 'application/wasm', '.wgsl': 'text/plain', '.txt': 'text/plain' }
const server = createServer(async (req, res) => {
  const name = req.url === '/' ? 'index.html' : req.url.slice(1)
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
  child = spawn(chrome, ['--headless=new','--disable-gpu','--disable-background-networking','--disable-component-update','--disable-sync','--no-first-run','--no-default-browser-check','--disable-extensions','--metrics-recording-only','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE localhost, EXCLUDE 127.0.0.1','--no-proxy-server','--remote-debugging-port=0','--remote-debugging-address=127.0.0.1','--user-data-dir='+profile,'--window-size=900,700','about:blank'], { stdio: ['ignore', log.fd, log.fd] })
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
  await cdp('Page.navigate', {url:'http://127.0.0.1:'+server.address().port+'/'})
  try { await until(() => evaluate("document.querySelectorAll('#access button[role=switch]').length === 3 && document.querySelector('#counter').textContent.includes('at rest')"), 'three switches, idle') }
  catch (err) { console.error(await evaluate("document.body.innerText")); throw err }
  const rows = () => evaluate("[...document.querySelectorAll('#access button[role=switch]')].map(b=>({id:b.dataset.id,name:b.ariaLabel,checked:b.ariaChecked,y:b.getBoundingClientRect().y}))")
  const first = await rows()
  assert.equal(first.length,3)
  assert.equal(first[0].checked,'true')
  assert.equal(first[1].checked,'false')
  const renderer = await evaluate("document.querySelector('#status').textContent")
  assert.match(renderer,/Canvas 2D/)
  const painted = await evaluate("(()=>{const c=document.querySelector('#back'); const ctx=c.getContext('2d'); if(!ctx) return false; const data=ctx.getImageData(0,0,c.width,c.height).data; return data.some((v,i)=>i%4===3&&v>0)})()")
  assert.equal(painted,true)
  await evaluate("(()=>{const s=document.querySelector('#surface'); s.focus(); s.dispatchEvent(new KeyboardEvent('keydown',{key:'r',bubbles:true}));})()")
  const second = await rows()
  assert.equal(second[0].id,first[1].id)
  assert.equal(second[1].id,first[0].id)
  assert.equal(second[1].checked,'true')
  const id = first[0].id
  await evaluate(`document.querySelector('[data-id="${id}"]').click()`)
  assert.equal((await rows()).find(r=>r.id===id).checked,'false')
  await cdp('Input.dispatchMouseEvent',{type:'mouseMoved',x:10,y:10})
  const point = await evaluate(`(()=>{const r=document.querySelector('[data-id="${id}"]').getBoundingClientRect();return {x:r.x+r.width-40,y:r.y+r.height/2}})()`)
  await evaluate("document.querySelector('#surface').addEventListener('pointerdown',e=>{window.fixturePointer=e.pointerId},{once:true})")
  await cdp('Input.dispatchMouseEvent',{type:'mousePressed',button:'left',clickCount:1,...point})
  const pointerId = await evaluate("window.fixturePointer")
  assert.ok(Number.isInteger(pointerId))
  // Explicit cancellation is a browser synthetic event; follow it with a real CDP release.
  await evaluate(`document.querySelector('#surface').dispatchEvent(new PointerEvent('pointercancel',{pointerId:${pointerId},isPrimary:true,bubbles:true}))`)
  await cdp('Input.dispatchMouseEvent',{type:'mouseReleased',button:'left',clickCount:1,...point})
  assert.equal((await rows()).find(r=>r.id===id).checked,'false')
  await until(()=>evaluate("document.querySelector('#counter').textContent.includes('at rest')"),'idle after input')
  const counter = await evaluate("document.querySelector('#counter').textContent")
  await delay(350)
  assert.equal(await evaluate("document.querySelector('#counter').textContent"),counter)
  console.log(JSON.stringify({renderer, painted, before:first, after:await rows(), pointer:'CDP press/release; explicit pointercancel', idle:counter, stableMs:350}))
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
