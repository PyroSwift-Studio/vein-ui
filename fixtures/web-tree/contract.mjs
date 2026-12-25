import assert from 'node:assert/strict'
import {mutateExport} from './wasm-mutation.mjs'
import {corruptExport} from './corrupt-export.mjs'
import {readFile} from 'node:fs/promises'
import {join,resolve} from 'node:path'
import {pathToFileURL} from 'node:url'
const wasm = await readFile(join(process.argv[2], 'surface.wasm'))
const {module,instance:{exports:e}} = await WebAssembly.instantiate(wasm,{})
assert.deepEqual(WebAssembly.Module.imports(module),[])
e.__wasm_call_ctors?.()
const epoch=0xabcdef0123456789n, foreign=epoch+1n
const handle=e.open_surface(400,160,1,epoch)
assert.ok(handle)
const h=e.blood_alloc(128,16)
const step=(kind=0,win=0n,rev=0n,nonce=epoch,a=0,b=0,mods=0,n=32)=>e.step_surface(handle,1000000n,kind,mods,a,b,nonce,win,rev,h,n)
const view=()=>new DataView(e.memory.buffer,h,128)
const receipt=()=>[view().getBigUint64(112,true),view().getBigUint64(120,true)]
const names=()=>{
  const n=view().getUint32(48,true), ptr=e.blood_alloc(n,16)
  assert.equal(e.read_surface_names(handle,epoch,ptr,n),n)
  return new TextDecoder('utf-8',{fatal:true}).decode(new Uint8Array(e.memory.buffer,ptr,n))
}
assert.equal(step(0,0n,0n,epoch,0,0,0,31),0)
assert.equal(step(0,0n,0n,foreign),0)
assert.equal(step(),1)
assert.equal(view().getUint32(0,true),2)
assert.equal(view().getUint32(104,true),1)
assert.equal(view().getUint32(108,true),1)
const [w,r]=receipt()
assert.ok(w && r)
assert.match(names(),/Alpha/)
assert.equal(step(4,w,r),0,'uncomposed pointer refused')
assert.equal(e.web_receipt(handle,foreign,w,r,1),0)
assert.equal(e.web_receipt(handle,epoch,w+1n,r,1),0)
assert.equal(e.web_receipt(handle,epoch,w,r+1n,1),0)
assert.equal(e.close_surface(handle,foreign),0)
assert.equal(e.read_surface_names(handle,foreign,h,128),0)
assert.equal(e.web_receipt(handle,epoch,w,r,0),1,'dropped')
assert.equal(e.web_receipt(handle,epoch,w,r,1),0,'cannot turn dropped receipt into composed')
assert.equal(step(4,w,r),0,'dropped route refused')
assert.equal(step(),1)
const [w2,r2]=receipt()
assert.equal(w2,w)
assert.ok(r2>r)
assert.equal(e.web_receipt(handle,epoch,w2,r2,1),1)
assert.equal(e.web_receipt(handle,epoch,w2,r2,1),0,'replay receipt refused')
assert.equal(step(4,w,r),0,'old route refused')
assert.equal(step(7,w,r,epoch,13),0,'old keyboard basis refused')
assert.equal(step(17,w2,r2,foreign,123,456,1),0,'foreign semantic epoch refused')
const text=()=>{
  const n=view().getUint32(40,true), ptr=e.blood_alloc(n,16)
  assert.equal(e.read_surface_text(handle,epoch,ptr,n),n)
  return new Uint8Array(e.memory.buffer,ptr,n).slice()
}
const namesBeforeForeign=names(), textBeforeForeign=text()
assert.equal(step(17,w2,r2,epoch,123,456,1),1,'unknown semantic id cannot activate')
assert.equal(names(),namesBeforeForeign,'foreign target cannot mutate retained scene')
assert.deepEqual(text(),textBeforeForeign,'foreign semantic target cannot activate hidden action')
if(view().getUint32(108,true)===1) { const [w3,r3]=receipt(); assert.ok(e.web_receipt(handle,epoch,w3,r3,1)) }
assert.equal(step(10,w2,r2),0,'unsupported event rejected')

const prior=e.memory.buffer
const old=new Uint8Array(prior,h,128)
e.memory.grow(1)
assert.equal(old.byteLength,0)
assert.equal(step(),1)
assert.equal(view().getUint32(0,true),2)
assert.equal(e.close_surface(handle,epoch),1)
assert.equal(e.close_surface(handle,epoch),0)
assert.equal(step(),0)
assert.equal(e.web_receipt(handle,epoch,w2,r2,1),0)
console.log('PASS: zero imports, exact header, pending/foreign/stale/drop/close refusal, memory.grow invalidates views, fresh receipt recovers')
// The export ABI can trap before Blood enters a function. Raw callers are
// trusted embedders, so the production loader, not the recoverable Wasm runtime,
// retires a whole instance on any trap. Exercise a real runtime trap by replacing
// only the selected exported function body in a disposable module.
const {openWindow}=await import(pathToFileURL(resolve(process.argv[2],'window.js')).href)
let composed=0
const trapped=await openWindow(mutateExport(wasm,'step_surface',[0x00,0x00,0x0b]),400,160,true,()=>{ composed++ })
assert.throws(()=>trapped.step(0))
assert.equal(trapped.dead,true)
assert.throws(()=>trapped.step(1),/must be reopened/)
assert.equal(composed,0)
trapped.close()
console.log('PASS: real Wasm unreachable trap retires loader instance; no compositor callback')
const malformed=await openWindow(mutateExport(wasm,'read_surface_controls',[0x00,0x41,0x00,0x0b]),400,160,true,()=>{ composed++ })
assert.throws(()=>malformed.step(0),/Plane count changed/)
assert.equal(malformed.dead,true)
assert.equal(composed,0)
console.log('PASS: actual Wasm malformed plane count retires loader before compositor callback')

// Append one function of the original export's exact signature, redirect the
// export to it, call the original function, preserve its count/status on the
// stack, then corrupt one field in the actual returned bytes. No fake loader,
// renderer or buffer; the real module writes every other byte.
const malformedCases=[
  ['radius half-float NaN','read_surface_quads',4,2,40,0x7e00,0x3b,/Malformed\/unsupported raw quad/],
  ['fill alpha half-float NaN','read_surface_quads',4,2,62,0x7e00,0x3b,/Malformed\/unsupported raw quad/],
  ['second ink infinity','read_surface_quads',4,2,64,0x7c00,0x3b,/Malformed\/unsupported raw quad/],
  ['shadow offset infinity','read_surface_quads',4,2,74,0xfc00,0x3b,/Malformed\/unsupported raw quad/],
  ['unknown quad flag','read_surface_quads',4,2,36,2,0x36,/Malformed\/unsupported raw quad/],
  ['unknown face enum','read_surface_runs',4,2,42,255,0x3a,/Malformed text run/],
  ['invalid text alignment','read_surface_runs',4,2,43,3,0x3a,/Malformed text run/],
  ['unknown control flag','read_surface_controls',4,2,57,64,0x3a,/Invalid control plane/],
  ['unsupported control role','read_surface_controls',4,2,56,8,0x3a,/Invalid control plane/],
  ['QUIT contradicts new route','step_surface',11,9,4,16,0x36,/Quit frame cannot submit/],
]
let failed=0
for(const [label,name,argc,ptr,offset,value,opcode,pattern] of malformedCases){
  let invoked=0
  const ui=await openWindow(corruptExport(wasm,name,argc,ptr,offset,value,opcode),400,160,true,()=>{invoked++})
  try {
    assert.throws(()=>ui.step(0),pattern)
    assert.equal(invoked,0)
    assert.equal(ui.dead,true)
    assert.throws(()=>ui.step(1),/must be reopened/)
    console.log('REJECTED before compositor: '+label)
  } catch(err){
    failed++
    console.error('BYPASS: '+label+' compositor callbacks='+invoked+' retired='+ui.dead+' '+err.message)
  } finally {ui.close()}
}
assert.equal(failed,0,'malformed same-count content must not reach compositor')
// The upstream banded text sentinel is an intentional bit representation,
// not a float NaN. It must survive validation (the test deliberately aborts
// before any composition receipt, rather than making a synthetic display claim).
let sentinel=corruptExport(wasm,'read_surface_runs',4,2,16,-1,0x36)
sentinel=corruptExport(sentinel,'read_surface_runs',4,2,20,1,0x36)
sentinel=corruptExport(sentinel,'read_surface_runs',4,2,43,32|64|8,0x3a)
let sentinelReached=0
const sentinelUI=await openWindow(sentinel,400,160,true,frame=>{
  assert.equal(frame.runs[0].band,1)
  assert.equal(frame.runs[0].bounds.every(v=>v===0),true)
  sentinelReached++
  throw Error('Test compositor abort')
})
assert.throws(()=>sentinelUI.step(0),/Test compositor abort/)
assert.equal(sentinelReached,1)
assert.equal(sentinelUI.dead,true)
console.log('ACCEPTED valid packed NO_CLIP banded run; test aborted before receipt')
