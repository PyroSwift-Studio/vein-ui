import assert from 'node:assert/strict'
import {mutateExport} from './wasm-mutation.mjs'
import {corruptExport} from './corrupt-export.mjs'
import {readFile} from 'node:fs/promises'
import {join,resolve} from 'node:path'
import {pathToFileURL} from 'node:url'
const dir=resolve(process.argv[2]),wasm=await readFile(join(dir,'surface.wasm'))
const {openWindow}=await import(pathToFileURL(join(dir,'window.js')).href)
let frame
const u=await openWindow(wasm,400,600,true,f=>{frame=f})
u.step(0)
const get=name=>frame.controls.find(c=>c.name===name)
const act=(name,mod)=>{const {id}=get(name);u.step(1,17,mod,Number(id&0xffffffffn),Number(id>>32n))}
const first=get('First'),second=get('Second'),disabled=get('Disabled option'),range=get('Amount'),basic=get('Basic'),advanced=get('Advanced')
assert.ok(second.id>0x7fffffffffffffffn&&range.id>0xffffffffn)
assert.equal(first.semantic.selected,true)
assert.equal(disabled.flags&8,8)
const group=frame.semanticExtras.find(s=>s.role===1)
assert.equal(first.semantic.parent,group.id)
assert.equal(group.active,first.id)
assert.equal(frame.semanticExtras.find(s=>s.id===group.labelledby).label,'Choose mode')
assert.deepEqual(range.semantic.range,[0n,10n,5n,2n])
assert.equal(frame.semanticExtras.find(s=>s.id===range.semantic.description).label,'Adjust amount')
const tablist=frame.semanticExtras.find(s=>s.role===3)
const panel=frame.semanticExtras.find(s=>s.role===5)
assert.equal(basic.semantic.parent,tablist.id)
assert.equal(basic.semantic.controls,panel.id)
assert.equal(panel.labelledby,basic.id)
assert.equal(range.semantic.parent,panel.id)
act('Disabled option',1)
assert.equal(get('First').semantic.selected,true)
act('Second',1)
assert.equal(get('Second').semantic.selected,true)
assert.equal(frame.semanticExtras.find(s=>s.role===1).active,second.id)
act('Advanced',1)
assert.equal(get('Advanced').semantic.selected,true)
assert.equal(frame.semanticExtras.find(s=>s.role===5).labelledby,advanced.id)
assert.equal(get('Amount').id,range.id)
assert.ok(frame.runs.some(r=>r.text==='Advanced value: 5'))
act('Amount',4);assert.equal(get('Amount').semantic.range[2],7n)
act('Amount',7);assert.equal(get('Amount').semantic.range[2],10n)
act('Amount',4);assert.equal(get('Amount').semantic.range[2],10n)
act('Amount',6);assert.equal(get('Amount').semantic.range[2],0n)
assert.ok(frame.runs.some(r=>r.text==='Advanced value: 0'))
act('Amount',5);assert.equal(get('Amount').semantic.range[2],0n)
act('Second',4);assert.equal(get('Amount').semantic.range[2],0n)
act('Retire choice',1);assert.equal(get('Second'),undefined)
assert.equal(frame.semanticExtras.find(s=>s.role===1).active,first.id)
act('Restore choice',1);assert.equal(get('Second').id,second.id)
act('Open semantic modal',1);assert.ok(frame.modal);assert.equal(frame.semanticExtras.length,0);assert.equal(get('Amount'),undefined)
act('Close semantic modal',1);assert.equal(get('Amount').semantic.range[2],0n)
u.close()
console.log('PASS: exact unsigned identity, choice/group active, selected tab/panel label and slider relation, disabled and role mismatch, typed clamped endpoint, retired and modal projection')

// Independently call the exact retained Wasm event bridge with old, pending,
// foreign and disabled owners. Accepted frame service is not an accepted action.
const {instance:{exports:e}}=await WebAssembly.instantiate(wasm,{})
e.__wasm_call_ctors?.()
const epoch=0x123456789abcdefn,h=e.open_surface(400,600,1,epoch),p=e.blood_alloc(128,16)
const view=()=>new DataView(e.memory.buffer,p,128)
const stamp=()=>[view().getBigUint64(112,true),view().getBigUint64(120,true)]
const step=(kind,mods,id,w,r,nonce=epoch)=>e.step_surface(h,1000000n,kind,mods,Number(id&0xffffffffn),Number(id>>32n),nonce,w,r,p,32)
const amount=()=>e.web_semantic_word(h,epoch,range.id,8)
assert.equal(step(0,0,0n,0n,0n),1)
const old=stamp()
assert.equal(step(17,4,range.id,...old),0,'pending stamp refused')
assert.equal(e.web_receipt(h,epoch,...old,1),1)
assert.equal(step(17,4,range.id,...old,epoch+1n),0,'foreign epoch refused')
assert.equal(step(17,4,range.id,...old),1)
assert.equal(amount(),7n)
const now=stamp();assert.ok(now[1]>old[1]);assert.equal(e.web_receipt(h,epoch,...now,1),1)
assert.equal(step(17,4,range.id,...old),0,'stale exact frame refused')
assert.equal(amount(),7n)
assert.equal(step(17,4,range.id+1n,...now),1,'foreign owner no-op')
assert.equal(amount(),7n)
assert.equal(e.close_surface(h,epoch),1)
assert.equal(step(17,4,range.id,...now),0)
console.log('PASS: raw pending, foreign epoch/owner, old stamp and closed typed requests fail without mutation')

// Actual modified Wasm exports, not fake JS-side frames: malformed semantic
// discriminator and contradictory same-count native selected flags must fail
// before a semantic/paint receipt can grant action authority.
for(const [label,bytes] of [
  ['semantic flags above bounded role/state',mutateExport(wasm,'web_semantic_word',[0,0x42,0x80,0xc0,0x00,0x0b])],
  ['native selected flag contradicts sidecar',corruptExport(wasm,'read_surface_controls',4,2,57,16,0x3a)]
]){
  let committed=0
  const corrupted=await openWindow(bytes,400,600,true,()=>committed++)
  assert.throws(()=>corrupted.step(0),/Invalid semantic flags|Invalid control plane/)
  assert.equal(committed,0);assert.equal(corrupted.dead,true)
  corrupted.close();console.log('REJECTED before compositor: '+label)
}
