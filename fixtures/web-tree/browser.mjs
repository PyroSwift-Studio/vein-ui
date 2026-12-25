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
