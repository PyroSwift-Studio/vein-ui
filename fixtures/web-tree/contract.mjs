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

// Append one function of the original export's exact signature, redirect the
// export to it, call the original function, preserve its count/status on the
// stack, then corrupt one field in the actual returned bytes. No fake loader,
// renderer or buffer; the real module writes every other byte.
function corruptExport(bytes, name, argc, pointerArg, offset, value, opcode) {
  const src = new Uint8Array(bytes)
  const read = (arr,p) => { let v=0,s=0,b; do { b=arr[p++]; v+=(b&127)*2**s;s+=7 } while(b&128); return [v,p] }
  const leb = v => { const a=[]; do { let b=v&127;v=Math.floor(v/128);if(v)b|=128;a.push(b) } while(v);return a }
  const sleb = v => { const a=[]; do { let b=v&127;v>>=7;const done=(v===0 && !(b&64))||(v===-1&&(b&64));if(!done)b|=128;a.push(b);if(done)break } while(true); return a }
  let at=8, original=-1, functionTypes=[], exp=[], sections=[]
  while (at<src.length) {
    const id=src[at++]; let len; [len,at]=read(src,at)
    const payload=src.subarray(at,at+len); sections.push({id,payload}); at+=len
    if(id===3) {
      let count,p;[count,p]=read(payload,0)
      for(let i=0;i<count;i++){let type;[type,p]=read(payload,p);functionTypes.push(type)}
      assert.equal(p,payload.length)
    }
    if(id===7) {
      let count,p;[count,p]=read(payload,0)
      for(let i=0;i<count;i++){
        let n;[n,p]=read(payload,p);const key=payload.subarray(p,p+n);p+=n
        const kind=payload[p++]; let index;[index,p]=read(payload,p)
        if(new TextDecoder().decode(key)===name && kind===0) original=index
        exp.push({key,kind,index})
      }
      assert.equal(p,payload.length)
    }
  }
  // This fixture proves zero imports above, so defined and export indices match.
  assert.ok(original>=0 && original<functionTypes.length)
  const wrapper=functionTypes.length
  const body=[0,...Array.from({length:argc},(_,i)=>[0x20,...leb(i)]).flat(),0x10,...leb(original),0x20,...leb(pointerArg),0x41,...sleb(value),opcode,0,...leb(offset),0x0b]
  const replacement=sections.map(({id,payload})=>{
    if(id===3) payload=Buffer.from([...leb(wrapper+1),...functionTypes.flatMap(leb),...leb(functionTypes[original])])
    if(id===7) payload=Buffer.from([...leb(exp.length),...exp.flatMap(({key,kind,index})=>[...leb(key.length),...key,kind,...leb(kind===0 && index===original && new TextDecoder().decode(key)===name?wrapper:index)])])
    if(id===10) {
      const [count,p]=read(payload,0);assert.equal(count,wrapper)
      payload=Buffer.concat([Buffer.from(leb(count+1)),Buffer.from(payload.subarray(p)),Buffer.from(leb(body.length)),Buffer.from(body)])
    }
    return Buffer.concat([Buffer.from([id]),Buffer.from(leb(payload.length)),Buffer.from(payload)])
  })
  const result=Buffer.concat([Buffer.from(src.subarray(0,8)),...replacement])
  assert.ok(WebAssembly.validate(result),'malformed-control wrapper must be real valid Wasm')
  return result
}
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
