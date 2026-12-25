import assert from 'node:assert/strict'
import {setTimeout as delay} from "node:timers/promises"

export async function checkEditor({cdp,evaluate,until,url,lane,target}) {
  await cdp('Page.enable')
  // Transparent test witness: record actual Wasm edit opcode/result, not a fake editor.
  await cdp('Page.addScriptToEvaluateOnNewDocument',{source:`const originalInstantiate=WebAssembly.instantiate.bind(WebAssembly);window.editWitness=[];WebAssembly.instantiate=async(...a)=>{const result=await originalInstantiate(...a);if(!result.instance?.exports.edit_surface)return result;const exports={...result.instance.exports};const edit=exports.edit_surface;exports.edit_surface=(...args)=>{const ok=edit(...args);window.editWitness.push([args[5],ok]);return ok};return {...result,instance:{exports}}}`})
  if(lane==='editor-gpu') await cdp('Page.addScriptToEvaluateOnNewDocument',{source:`if(navigator.gpu){const orig=navigator.gpu.requestAdapter.bind(navigator.gpu);navigator.gpu.requestAdapter=async(...a)=>{const adapter=await orig(...a);if(adapter)window.testAdapter={vendor:adapter.info.vendor,architecture:adapter.info.architecture,isFallbackAdapter:adapter.info.isFallbackAdapter};return adapter}}`})
  await cdp('Emulation.setDeviceMetricsOverride',{width:800,height:700,deviceScaleFactor:1.25,mobile:false})
  await cdp('Page.navigate',{url:url+'/editor.html?backend='+(lane==='editor-gpu'?'gpu':'canvas')})
  const initial='A👩‍💻中אב'
  const result=[]
  const value=()=>evaluate("document.querySelector('#access input')?.value??null")
  const active=()=>evaluate("document.activeElement?.ariaLabel??''")
  const idle=()=>until(()=>evaluate("document.querySelector('#counter')?.textContent.includes('at rest')"),'editor idle')
  await until(()=>evaluate("document.querySelector('#access input')?.value === 'A👩‍💻中אב'"),'native editor')
  await idle()
  const focus=async()=>{
    const p=await evaluate("(()=>{const r=document.querySelector('#access input').getBoundingClientRect();return {x:r.x+r.width/2,y:r.y+r.height/2}})()")
    await cdp('Input.dispatchMouseEvent',{type:'mousePressed',...p,button:'left',clickCount:1})
    await cdp('Input.dispatchMouseEvent',{type:'mouseReleased',...p,button:'left',clickCount:1})
    await until(async()=>await active()==='Name','editor focused')
  }
  async function selection(a,c) {
    await evaluate(`(()=>{const n=document.querySelector('#access input');n.setSelectionRange(${a},${c});n.dispatchEvent(new Event('select'));return [n.selectionStart,n.selectionEnd]})()`)
    await until(()=>evaluate(`(()=>{const n=document.querySelector('#access input');return n.selectionStart===${a} && n.selectionEnd===${c}})()`),'selection')
  }
  async function button(name) {
    await evaluate(`[...document.querySelectorAll('#surface button')].find(n=>n.ariaLabel===${JSON.stringify(name)}).click()`)
    await idle()
  }
  await focus()
  const fieldId=await evaluate("document.querySelector('#access input').dataset.id")
  assert.match(fieldId,/^[a-f0-9]{16}$/)
  const ax=await cdp('Accessibility.getFullAXTree')
  const textbox=ax.nodes.find(n=>n.role?.value==='textbox'&&n.name?.value==='Name')
  assert.ok(textbox,'actual Chrome accessible tree textbox')
  assert.equal(textbox.value?.value,initial)
  result.push('native textbox and value in Chrome AX tree')
  await selection(1,6)  // UTF-16 indexes encompass 👩‍💻, 11 UTF-8 bytes.
  // Native browser clipboard event, isolated synthetic data; no global clipboard read/write.
  await evaluate(`(()=>{const n=document.querySelector('#access input');let d=new DataTransfer();d.setData('text/plain','漢');n.dispatchEvent(new ClipboardEvent('paste',{clipboardData:d,cancelable:true,bubbles:true}));})()`)
  await until(async()=>await value()==='A漢中אב','paste replaces whole emoji')
  result.push('clipboard event replacing UTF16 emoji cluster')
  await selection(2,2)
  await delay(100)

  await evaluate("window.imeEvents=[];for(let t of ['compositionstart','compositionupdate','compositionend','beforeinput','input','select'])document.querySelector('#access input').addEventListener(t,e=>imeEvents.push([t,e.inputType,e.isComposing,e.data,e.target.isComposing?.()]),true)")
  const start=await evaluate("window.editWitness.length")
  // Real Chromium IME protocol preedit and committed text: not dispatching
  // user-crafted composition/input events into the adapter.
  await cdp('Input.imeSetComposition',{text:'にほ',selectionStart:2,selectionEnd:2})
  await until(async()=>await value()==='A漢にほ中אב','native preedit visible')
  const preeditWitness=await evaluate(`({edits:window.editWitness.slice(${start}),events:window.imeEvents})`)
  assert.ok(preeditWitness.edits.every(([op])=>op===0),'preedit does not mutate Tree '+JSON.stringify(preeditWitness))
  await cdp('Input.insertText',{text:'日本'})
  await until(async()=>await value()==='A漢日本中אב','native IME commit')
  await idle()
  assert.equal(await evaluate("document.querySelector('#access input').dataset.id"),fieldId)
  assert.deepEqual((await evaluate(`window.editWitness.slice(${start})`)).filter(([op,ok])=>op!==0&&ok),[[8,1]],'one accepted IME commit')
  result.push('CDP native IME preedit and single committed replacement')
  await selection(4,4)
  await cdp('Input.imeSetComposition',{text:'取消',selectionStart:2,selectionEnd:2})
  await until(async()=>await value()==='A漢日本取消中אב','second preedit')
  await cdp('Input.imeSetComposition',{text:'',selectionStart:0,selectionEnd:0})
  await until(async()=>await value()==='A漢日本中אב','IME canceled restores committed text')
  result.push('CDP native IME cancellation')
  // DOM action while composing changes the model through Tree, not DOM.
  await selection(4,4)
  await cdp('Input.imeSetComposition',{text:'変',selectionStart:1,selectionEnd:1})
  await until(async()=>await value()==='A漢日本変中אב','third preedit')
  await button('Replace field')
  await cdp('Input.insertText',{text:'stale'})
  await until(async()=>await value()==='external','stale composition denied against changed version')
  result.push('changed text basis denies stale composition')
  await button('Open editor modal')
  assert.equal(await value(),null)
  assert.equal(await evaluate("document.querySelector('#access').inert"),true)
  await button('Close editor modal')
  await until(async()=>await value()==='external','modal restores keyed field')
  await button('Retire field')
  assert.equal(await value(),null)
  await button('Restore field')
  await until(async()=>await value()===initial,'fresh owner restores initial field')
  result.push('modal/retired background field absent; fresh owner')
  await focus()
  await selection(1,1)
  await cdp('Input.imeSetComposition',{text:'隠',selectionStart:1,selectionEnd:1})
  await until(async()=>await value()==='A隠👩‍💻中אב','preedit before hidden tab')
  const auxiliary=await cdp('Target.createTarget',{url:'about:blank',background:false})
  await cdp('Target.activateTarget',{targetId:auxiliary.targetId})
  try {
    await until(()=>evaluate("document.visibilityState==='hidden' && document.querySelector('#counter').textContent.includes('suspended')"),'actual tab hidden')
    assert.equal(await value(),initial,'hidden tab cancels DOM preedit without committing')
    const before=await evaluate('window.editWitness.length')
    await evaluate(`(()=>{const n=document.querySelector('#access input');n.value='hidden';n.dispatchEvent(new InputEvent('input',{data:'hidden',inputType:'insertFromComposition',bubbles:true}));})()`)
    assert.equal(await evaluate('window.editWitness.length'),before,'hidden input cannot route to Wasm')
  } finally {
    await cdp('Target.activateTarget',{targetId:target})
    await cdp('Target.closeTarget',{targetId:auxiliary.targetId})
  }
  await until(async()=>await value()===initial,'foreground restores exact field value')
  result.push('actual hidden-tab cancellation and hidden edit denied')
  const status=await evaluate("document.querySelector('#status').textContent")
  const adapter=await evaluate('window.testAdapter??null')
  if(lane==='editor-gpu') assert.equal(adapter?.isFallbackAdapter,false)
  assert.equal(status,'Vein / Blood Wasm / '+(lane==='editor-gpu'?'WebGPU':'Canvas 2D'))
  await evaluate("window.dispatchEvent(new PageTransitionEvent('pagehide',{persisted:false}))")
  assert.equal(await value(),null)
  console.log(JSON.stringify({lane,status,adapter,result,browserAX:true,physicalScreenReader:false,physicalIME:false}))
}
