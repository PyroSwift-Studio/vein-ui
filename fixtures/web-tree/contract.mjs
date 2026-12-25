import assert from 'node:assert/strict'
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
function mutateExport(bytes, name, replacement) {
  const src = new Uint8Array(bytes)
  let at=8, exportIndex=-1, code=null
  const uleb = (arr, p) => { let value=0, shift=0,b; do { b=arr[p++]; value+=(b&127)*2**shift; shift+=7 } while(b&128); return [value,p] }
  const leb = value => { const a=[]; do { let b=value&127; value=Math.floor(value/128); if(value)b|=128; a.push(b) } while(value); return Buffer.from(a) }
  while(at<src.length) {
    const start=at, id=src[at++]; let len; [len,at]=uleb(src,at)
    const end=at+len
    if(id===7) {
      let count,p; [count,p]=uleb(src,at)
      for(let i=0;i<count;i++) {
        let n; [n,p]=uleb(src,p)
        const key=new TextDecoder().decode(src.subarray(p,p+n)); p+=n
        const kind=src[p++]; let idx; [idx,p]=uleb(src,p)
        if(key===name && kind===0) exportIndex=idx
      }
    }
    if(id===10) code={start,at,end}
    at=end
  }
  assert.ok(exportIndex>=0 && code)
  let count,p; [count,p]=uleb(src,code.at)
  const bodies=[leb(count)]
  for(let i=0;i<count;i++) {
    let len; [len,p]=uleb(src,p)
    if(i===exportIndex) bodies.push(leb(replacement.length),Buffer.from(replacement))
    else bodies.push(leb(len),Buffer.from(src.subarray(p,p+len)))
    p+=len
  }
  assert.equal(p,code.end)
  const payload=Buffer.concat(bodies)
  const result=Buffer.concat([Buffer.from(src.subarray(0,code.start)),Buffer.from([10]),leb(payload.length),payload,Buffer.from(src.subarray(code.end))])
  assert.equal(WebAssembly.validate(result),true)
  return result
}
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
