import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'
import {resolve} from 'node:path'
import {pathToFileURL} from 'node:url'
import {performance} from 'node:perf_hooks'
const dir=resolve(process.argv[2]), bytes=await readFile(dir+'/surface.wasm')
const {HEADER,A11Y,EV,A11Y_ACT}=await import(pathToFileURL(dir+'/abi.js').href)
const {instance:{exports:e}}=await WebAssembly.instantiate(bytes,{})
e.__wasm_call_ctors?.()
const epoch=12345n, start=performance.now(), handle=e.open_surface(400,800,0,epoch)
assert.ok(handle,'managed fixture opens')
const p=e.blood_alloc(128,16), view=()=>new DataView(e.memory.buffer,p,128)
let stamp=[0n,0n], now=1000000n, peak=0, maxCounts=[0,0,0,0]
const word=i=>Number(e.web_managed_word(handle,epoch,i))
const step=(kind=0,mods=0,a=0,b=0,basis=stamp)=>e.step_surface(handle,++now,kind,mods,a,b,epoch,...basis,p,32)
function controls(){
  const n=view().getUint32(HEADER.controls,true), len=view().getUint32(HEADER.nameBytes,true)
  const cp=e.blood_alloc(n*64,16), np=e.blood_alloc(len,16)
  assert.equal(e.read_surface_controls(handle,epoch,cp,n),n)
  assert.equal(e.read_surface_names(handle,epoch,np,len),len)
  const names=new Uint8Array(e.memory.buffer,np,len), decoder=new TextDecoder()
  const out=Array.from({length:n},(_,i)=>{
    const d=new DataView(e.memory.buffer,cp+i*64,64)
    const at=d.getUint32(A11Y.labelAt,true), size=d.getUint32(A11Y.labelLen,true)
    return {id:d.getBigUint64(A11Y.id,true),name:decoder.decode(names.slice(at,at+size)),rect:[16,20,24,28].map(o=>d.getFloat32(o,true))}
  })
  e.blood_free(cp,n*64);e.blood_free(np,len);return out
}
function measure(){
  const counts=[word(1),view().getUint32(HEADER.controls,true),view().getUint32(HEADER.quads,true),view().getUint32(HEADER.runs,true)]
  counts.forEach((v,i)=>{assert.ok(v<=[32,128,512,128][i],JSON.stringify(counts));maxCounts[i]=Math.max(maxCounts[i],v)})
  peak=Math.max(peak,e.memory.buffer.byteLength)
  assert.ok(peak<=256*1024*1024)
  return counts
}
function compose(drawn=1){
  measure()
  if(view().getUint32(108,true)===0)return
  assert.equal(view().getUint32(108,true),1)
  stamp=[view().getBigUint64(112,true),view().getBigUint64(120,true)]
  assert.ok(e.web_receipt(handle,epoch,...stamp,drawn))
}
function press(name, basis=stamp){
  const c=controls().find(c=>c.name===name)
  assert.ok(c,name)
  return step(EV.a11yAction,A11Y_ACT.press,Number(c.id&0xffffffffn),Number(c.id>>32n),basis)
}
assert.equal(step(),1); compose()
const cold=performance.now()-start
assert.equal(word(0),100000);assert.equal(word(4),0)
assert.ok(cold<=30000)
const old=stamp
assert.equal(press('Request record 55555'),1)
assert.equal(word(5),1);assert.equal(word(4),0)
assert.equal(press('Complete request',old),0,'pending receipt cannot authorize action')
compose()
assert.ok(controls().some(c=>c.name==='record 55555'),'remote key realized')
const requestedAnchor=word(2)
assert.ok(e.web_set_environment(handle,epoch,2,2,1,++now),'real environment accepted')
assert.equal(press('Complete request'),0,'old environment route refused')
assert.equal(step(),1); compose()
assert.equal(word(2),requestedAnchor,'font epoch preserves anchor')
assert.equal(press('Complete request'),1);compose()
assert.equal(word(5),4,'old collection request canceled by environment')
assert.equal(word(4),0)
assert.equal(press('Request record 55555'),1);compose()
assert.equal(press('Complete request'),1);compose()
assert.equal(word(4),55555,'fresh confirmed request selects exact owner')
assert.equal(word(5),3)
assert.equal(press('Measure realized rows'),1);compose()
assert.ok(word(6)>0)
const initialAnchor=word(2), initialMemory=e.memory.buffer.byteLength
assert.equal(step(EV.move,0,300*16,16),1);compose()
assert.equal(step(EV.scroll,0,0,-96*16),1);compose()
assert.equal(word(2),initialAnchor,'outside wheel cannot scroll collection')
const durations=[]
for(let i=0;i<20;i++){
  const row=controls().find(c=>/^record [0-9]+$/.test(c.name))
  const [x,y,w,h]=row.rect
  // Pointer coordinates originate in the actual realized option geometry.
  assert.equal(step(EV.move,0,Math.round((x+w/2)*16),Math.round((y+h/2)*16)),1)
  compose()
  const t=performance.now(), anchor=word(2)
  assert.equal(step(EV.scroll,0,0,-96*16),1)
  compose()
  assert.ok(word(2)>anchor,'wheel advances actual managed anchor')
  durations.push(performance.now()-t)
}
assert.ok(word(2)>initialAnchor)
const row=controls().find(c=>/^record [0-9]+$/.test(c.name))
const [x,y,w,h]=row.rect, cx=Math.round((x+w/2)*16), cy=Math.round((y+h/2)*16)
for(const kind of [EV.move,EV.down,EV.up]){assert.equal(step(kind,0,cx,cy),1);compose()}
assert.equal(word(4),Number(row.name.split(' ')[1]),'exact row pointer target selected')
assert.ok(e.memory.buffer.byteLength-initialMemory<=16*1024*1024)
console.log(JSON.stringify({scrolls:durations,rawP95:durations.sort((a,b)=>a-b)[18],coldMs:cold,peakBytes:peak,anchor:word(2),selected:word(4),measured:word(6),maxCounts,counts:measure()}))
assert.equal(e.close_surface(handle,epoch),1)
assert.equal(word(0),0)
