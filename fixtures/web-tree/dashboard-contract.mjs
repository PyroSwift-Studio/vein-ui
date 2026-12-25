import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'
import {join,resolve} from 'node:path'
import {pathToFileURL} from 'node:url'
import {mutateExport} from './wasm-mutation.mjs'
const dir=resolve(process.argv[2]), wasm=await readFile(join(dir,'surface.wasm'))
const {openWindow}=await import(pathToFileURL(join(dir,'window.js')).href)
const {EV,A11Y_ACT,EDIT_OP}=await import(pathToFileURL(join(dir,'abi.js')).href)
let frame
const u=await openWindow(wasm,488,900,true,f=>{frame=f})
u.step(0)
const get=name=>frame.controls.find(c=>c.name===name)
function act(name,mod=A11Y_ACT.press){const c=get(name);assert.ok(c,name);u.step(1,EV.a11yAction,mod,Number(c.id&0xffffffffn),Number(c.id>>32n))}
const alert=()=>frame.semanticExtras.find(x=>x.role===9)
assert.equal(alert().label,'Records ready')
assert.ok(get('Navigation'));assert.ok(!get('All records'))
assert.ok(frame.semanticExtras.some(x=>x.role===1&&x.label===''))
act('Request record 55555');act('Inspect');act('Open detail')
assert.equal(frame.modal,true)
assert.ok(!get('Refresh'));assert.ok(!get('Complete request'))
assert.equal(alert().label,'Set threshold')
assert.ok(frame.semanticExtras.every(x=>x.overlay))
assert.equal(get('Query').semantic.role,10)
act('Query',A11Y_ACT.focus)
const id=get('Query').id, basis=frame.focusRev
assert.equal(basis,0n,'legitimate initial empty edit revision')
assert.equal(u.edit(2,id,EDIT_OP.commit,0,0,'日本👩‍💻',basis),true)
u.step(3)
assert.equal(get('Query').value,'日本👩‍💻')
assert.notEqual(frame.focusRev,basis)
assert.equal(u.edit(4,id,EDIT_OP.commit,0,0,'old',basis),false)
act('Options')
assert.equal(get('Query').value,'日本👩‍💻')
act('Second')
assert.equal(get('Second').semantic.selected,true)
u.step(5,EV.key,0,27,0)
assert.ok(!get('Second'))
assert.equal(get('Query').value,'日本👩‍💻')
u.step(6,EV.key,0,27,0)
assert.ok(!get('Query'))
assert.equal(u.edit(7,id,EDIT_OP.commit,0,0,'retired',basis),false)
u.close()
// The initial 0 is admissible only when the independent binding confirms
// that exact revision, not simply any header with a zero value.
const changed=mutateExport(wasm,'web_field_revision',[0,0x42,0x07,0x0b])
const bad=await openWindow(changed,488,900,true,f=>{frame=f})
bad.step(0)
function badAct(name,mod=A11Y_ACT.press){const {id}=get(name);bad.step(1,EV.a11yAction,mod,Number(id&0xffffffffn),Number(id>>32n))}
badAct('Inspect')
badAct('Open detail')
assert.throws(()=>badAct('Query',A11Y_ACT.focus),/Invalid field selection/)
assert.ok(bad.dead);bad.close()
const forgedAlert=await openWindow(mutateExport(wasm,'web_alert_id',[0,0x42,0x01,0x0b]),488,900,true,()=>assert.fail('forged alert must not compose'))
assert.throws(()=>forgedAlert.step(0),/Invalid semantic relation/)
assert.ok(forgedAlert.dead);forgedAlert.close()
console.log('PASS: shared board retained Alert + empty native TextEntry revision, typed edit and stale/retired refusal; forged binding mismatch refused before compose')
