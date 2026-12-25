import assert from 'node:assert/strict'
import {corruptExport} from './corrupt-export.mjs'
import {readFile} from 'node:fs/promises'
import {join,resolve} from 'node:path'
import {pathToFileURL} from 'node:url'
const wasm=await readFile(join(process.argv[2],'surface.wasm'))
const {module,instance:{exports:e}}=await WebAssembly.instantiate(wasm,{})
assert.deepEqual(WebAssembly.Module.imports(module),[])
e.__wasm_call_ctors?.()
const epoch=0xabcdef0123456789n, h=e.open_surface(380,160,0,epoch), head=e.blood_alloc(128,16), info=e.blood_alloc(16,16), pixels=e.blood_alloc(16,16)
const encoded=new TextEncoder().encode("<svg width='2' height='2'><rect x='0' y='0' width='2' height='2' fill='#ff0000'/></svg>")
const src=e.blood_alloc(encoded.length,16)
new Uint8Array(e.memory.buffer,src,encoded.length).set(encoded)
const step=()=>{assert.equal(e.step_surface(h,0n,0,0,0,0,epoch,0n,0n,head,32),1);return new DataView(e.memory.buffer,head,128)}
const receipt=(v,drawn=1)=>e.web_receipt(h,epoch,v.getBigUint64(112,true),v.getBigUint64(120,true),drawn)
assert.equal(receipt(step()),1)
assert.equal(e.web_asset_request(h,epoch+1n,1n,2,2n,2n,src,encoded.length),0)
assert.equal(e.web_asset_request(h,epoch,1n,2,2n,2n,src,encoded.length),1)
assert.equal(receipt(step()),1) // bounded prepare, not a published raster
const image=step(), stamp=[image.getBigUint64(112,true),image.getBigUint64(120,true)]
assert.equal(image.getUint32(32,true),1)
assert.equal(e.web_asset_info(h,epoch,info,4),4)
assert.equal(e.web_asset_pixels(h,epoch+1n,1,pixels,16),0)
assert.equal(e.web_asset_pixels(h,epoch,0,pixels,16),0)
assert.equal(e.web_asset_pixels(h,epoch,1,pixels,15),0)
assert.equal(e.web_asset_pixels(h,epoch,1,pixels,16),16)
const old=new Uint8Array(e.memory.buffer,pixels,16)
assert.deepEqual([...old],Array(4).fill([255,0,0,255]).flat())
e.memory.grow(1)
assert.equal(old.byteLength,0)
assert.equal(e.web_asset_pixels(h,epoch,1,pixels,16),16)
assert.deepEqual([...new Uint8Array(e.memory.buffer,pixels,16)],Array(4).fill([255,0,0,255]).flat())
assert.equal(e.web_asset_request(h,epoch,2n,2,2n,2n,src,encoded.length),0,'pending presentation retains exact generation')
assert.equal(e.web_receipt(h,epoch,...stamp,0),1,'drop')
assert.equal(e.web_receipt(h,epoch,...stamp,1),0,'dropped frame cannot become composed')
const fresh=step()
assert.ok(fresh.getBigUint64(120,true)>stamp[1])
assert.equal(receipt(fresh),1)
assert.equal(e.close_surface(h,epoch),1)
assert.equal(e.web_asset_pixels(h,epoch,1,pixels,16),0)
assert.equal(e.web_asset_request(h,epoch,2n,2,2n,2n,src,encoded.length),0)
console.log('PASS: real asset ABI foreign/generation/extent/pending/close refusals, memory.grow invalidates view, dropped exact receipt cannot promote route, fresh retained asset recovers')
const large=await import(pathToFileURL(resolve(process.argv[2],'window.js')).href)
let extentBytes=0
const capped=await large.openWindow(wasm,380,160,false,frame=>{if(frame.asset){assert.equal(frame.asset.w,256);assert.equal(frame.asset.h,256);extentBytes=frame.asset.pixels.length;assert.equal(extentBytes,262144);for(let i=0;i<extentBytes;i+=4)assert.deepEqual([...frame.asset.pixels.subarray(i,i+4)],[255,0,0,255])}})
try {
  capped.step(0)
  assert.equal(capped.assetRequest(1,2,256,256,encoded),1)
  capped.step(0);capped.step(0)
  assert.equal(extentBytes,262144,'positive transfer at extent ceiling')
} finally {capped.close()}
console.log('PASS: actual transfer at 256x256 ceiling, all 65,536 literal RGBA texels')
let policyFrame
const policyWindow=await large.openWindow(wasm,380,160,false,frame=>{policyFrame=frame})
try {
  policyWindow.step(0)
  assert.equal(policyWindow.assetRequest(1,2,2,2,encoded),1)
  // The asset clock was advanced beyond the scene's latest step. An older
  // event must refuse, not report success while rejecting in the shared clock.
  assert.equal(policyWindow.assetPolicy(100,false,false),true)
  assert.equal(policyWindow.assetPolicy(50,true,true),false,'older-than-asset-clock policy must refuse')
  policyWindow.step(50)
  assert.equal(policyFrame.imageCount,0)
  assert.equal(policyFrame.wakeup.kind,'idle')
  assert.equal(policyWindow.assetPolicy(100,true,false),true)
  policyWindow.step(100);policyWindow.step(100)
  assert.equal(policyFrame.imageCount,1,'valid policy recovers the same source')
  assert.deepEqual([...policyFrame.asset.pixels],Array(4).fill([255,0,0,255]).flat())
} finally {policyWindow.close()}
console.log('PASS: out-of-order asset policy refused without changing hidden state; exact timestamp resumes')
let replacementFrame
const replacement=await large.openWindow(wasm,380,160,false,frame=>{replacementFrame=frame})
const motion=new TextEncoder().encode("<svg width='8' height='8'><rect id='1' x='1' y='1' width='2' height='2' fill='#ff0000'/></svg>")
const redAt=(x,y)=>replacementFrame.asset.pixels[(y*8+x)*4]===255
try {
  replacement.step(0)
  assert.equal(replacement.assetRequest(1,6,8,8,motion),1)
  replacement.step(0);replacement.step(0)
  replacement.step(20);replacement.step(20)
  assert.equal(replacement.assetPolicy(100,false,false),true)
  // Replacing while the scene lags the already accepted policy must not
  // move the shared clock backwards, yet elapsed animation starts at zero.
  assert.equal(replacement.assetRequest(2,6,8,8,motion),1)
  assert.equal(replacement.assetPolicy(50,true,false),false,'replacement must preserve latest clock stamp')
  replacement.step(50)
  assert.equal(replacementFrame.imageCount,0)
  assert.equal(replacement.assetPolicy(100,true,false),true)
  replacement.step(100);replacement.step(100)
  assert.equal(replacementFrame.asset.gen,2)
  assert.ok(redAt(1,1)&&!redAt(3,1),'new source starts at poster')
  replacement.step(150);replacement.step(150)
  assert.ok(redAt(3,1)&&!redAt(1,1),'new source reaches midpoint after 50ms')
  assert.equal(replacement.assetPolicy(200,true,false),true)
  assert.equal(replacement.assetRequest(3,6,8,8,motion),1)
  replacement.step(175)
  assert.equal(replacementFrame.imageCount,0)
  assert.deepEqual(replacementFrame.wakeup,{kind:'at',deadline:200},'no early deadline under lagging scene')
  replacement.step(200);replacement.step(200)
  assert.ok(redAt(1,1)&&!redAt(3,1),'visible replacement also restarts at poster')
} finally {replacement.close()}
console.log('PASS: replacement preserves monotonic policy stamp, new elapsed zero, stale event refused and no early wakeup')


const {openWindow}=await import(pathToFileURL(resolve(process.argv[2],'window.js')).href)
for(const [name,argc,ptr,offset,value,opcode,pattern] of [
  ['read_surface_images',4,2,56,2,0x36,/Malformed\/unsupported asset plane/], // foreign slot
  ['read_surface_images',4,2,60,4,0x36,/Malformed\/unsupported asset plane/], // overlay
  ['read_surface_images',4,2,0,0x7fc00000,0x36,/Malformed\/unsupported asset plane/], // NaN
  ['read_surface_images',4,2,48,0x7e00,0x3b,/Malformed\/unsupported asset plane/], // tint
]){
  let callbacks=0
  const u=await openWindow(corruptExport(wasm,name,argc,ptr,offset,value,opcode),380,160,false,()=>{callbacks++})
  try {
    u.step(0)
    assert.equal(u.assetRequest(1,2,2,2,encoded),1)
    u.step(0)
    const prior=callbacks
    assert.throws(()=>u.step(0),pattern)
    assert.equal(callbacks,prior)
    assert.equal(u.dead,true)
    console.log('PASS: actual same-count corrupt image plane rejected before composition, '+offset)
  } finally{u.close()}
}
