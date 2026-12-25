import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'
import {resolve} from 'node:path'
import {pathToFileURL} from 'node:url'
const dir=resolve(process.argv[2]), bytes=await readFile(dir+'/surface.wasm')
const {exports:e}=await WebAssembly.instantiate(new WebAssembly.Module(bytes),{})
e.__wasm_call_ctors?.()
const epoch=1234n, handle=e.open_surface(400,160,0,epoch)
assert.ok(handle)
const p=e.blood_alloc(128,16)
const view=()=>new DataView(e.memory.buffer,p,128)
const step=(now=1000000n,kind=0,win=0n,rev=0n)=>e.step_surface(handle,now,kind,0,0,0,epoch,win,rev,p,32)
const stamp=()=>[view().getBigUint64(112,true),view().getBigUint64(120,true)]
const set=(scale=1,font=1,flags=1,nonce=epoch,now=1000000n)=>e.web_set_environment(handle,nonce,scale,font,flags,now)
assert.equal(set(1,1,1,epoch+1n),0)
for(const [scale,font,flags] of [[NaN,1,1],[Infinity,1,1],[.1,1,1],[9,1,1],[1,0,1],[1,5,1],[1,1,16]]) assert.equal(set(scale,font,flags),0)
assert.equal(step(),1)
const old=stamp()
assert.equal(set(1.25),0,'cannot mutate pending receipt')
assert.ok(e.web_receipt(handle,epoch,...old,1)>0)
assert.equal(set(1.25),1)
assert.equal(step(1000000n,4,...old),0,'DPR invalidates prior route')
assert.equal(step(),1)
const next=stamp()
assert.ok(next[1]>old[1])
assert.ok(e.web_receipt(handle,epoch,...next,1)>0)
assert.equal(set(1.25,1,0),1)
assert.equal(step(2000000n),0,'hidden tree refuses frame')
assert.equal(step(2000000n,4,...next),0,'hidden tree refuses pointer')
assert.equal(set(2,1,7,epoch,2000000n),1)
assert.equal(step(1n,4,...next),0,'show does not re-admit previous route')
assert.equal(step(1n),1,'out of order tick clamped')
const resumed=stamp()
assert.ok(resumed[1]>next[1])
assert.ok(e.web_receipt(handle,epoch,...resumed,1)>0)
assert.equal(e.close_surface(handle,epoch),1)
assert.equal(set(2),0,'closed handle refuses environment')
// Advance the shared asset policy stamp through its trusted test interface;
// a stale full-environment hide must refuse before changing Tree visibility.
const second=e.open_surface(400,160,0,epoch+1n)
assert.ok(second)
assert.equal(e.web_asset_policy(second,epoch+1n,4000000n,1,0),1)
assert.equal(e.web_set_environment(second,epoch+1n,1,1,0,3000000n),0,'stale shared clock transition refuses atomically')
assert.equal(e.step_surface(second,4000000n,0,0,0,0,epoch+1n,0n,0n,p,32),1,'Tree still visible after refused hide')
assert.equal(e.close_surface(second,epoch+1n),1)
const {openWindow}=await import(pathToFileURL(dir+'/window.js').href)
let run
const ui=await openWindow(bytes,400,160,true,f=>{run=f.runs.find(r=>r.text==='Actions: 0')})
ui.setEnvironment(1,1,1,0); ui.step(1); const baseline={ink:run.ink,size:run.size}
ui.setEnvironment(1.75,2,7,2); ui.step(2); const enlarged={ink:run.ink,size:run.size}
assert.equal(enlarged.size,baseline.size*2)
assert.notEqual(enlarged.ink,baseline.ink,'theme token repainted')
ui.close()
console.log(JSON.stringify({raw:'invalid scale/font/flags, foreign/pending/old/hidden/closed route refused; resume/out-of-order accepted; stale shared clock hide atomic refusal', baseline,enlarged}))
