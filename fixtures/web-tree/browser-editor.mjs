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
  // The HTML editor uses the exact retained field font and text rect, not a
  // fixed CSS font. Capture actual rasterized editor ink at both scales.
  const sampleEditor=async()=>{
    await evaluate("document.activeElement.blur()")
    await idle()
    const geom=await evaluate(`(()=>{const n=document.querySelector('#access input'),r=n.getBoundingClientRect(),s=getComputedStyle(n);return {
      x:r.x+scrollX,y:r.y+scrollY,w:r.width,h:r.height,font:parseFloat(s.fontSize),line:parseFloat(s.lineHeight),
      top:parseFloat(s.paddingTop),bottom:parseFloat(s.paddingBottom),left:parseFloat(s.paddingLeft),right:parseFloat(s.paddingRight),value:n.value,id:n.dataset.id
    }})()`)
    assert.equal(geom.value,initial)
    assert.ok(geom.h>=geom.line+geom.top+geom.bottom-.5,'actual field can contain the scaled line')
    const {data}=await cdp('Page.captureScreenshot',{format:'png',captureBeyondViewport:true,clip:{x:geom.x+geom.left,y:geom.y+geom.top,width:geom.w-geom.left-geom.right,height:geom.h-geom.top-geom.bottom,scale:1}})
    const pixels=await evaluate(`(async()=>{const bytes=Uint8Array.from(atob('${data}'),c=>c.charCodeAt(0));const bm=await createImageBitmap(new Blob([bytes],{type:'image/png'}));
      const c=document.createElement('canvas');c.width=bm.width;c.height=bm.height;const ctx=c.getContext('2d');ctx.drawImage(bm,0,0);bm.close();
      const d=ctx.getImageData(0,0,c.width,c.height).data;let ink=0,lo=c.height,hi=-1;
      for(let y=0;y<c.height;y++)for(let x=0;x<c.width;x++){const i=(y*c.width+x)*4;if(d[i]>180&&d[i+1]>180&&d[i+2]>180){ink++;lo=Math.min(lo,y);hi=Math.max(hi,y)}}
      return {ink,inkHeight:hi-lo+1,width:c.width,height:c.height}})()`)
    return {...geom,...pixels}
  }
  const baselineFont=await sampleEditor()
  await cdp('Page.navigate',{url:url+'/editor.html?backend='+(lane==='editor-gpu'?'gpu':'canvas')+'&fontScale=2'})
  await until(async()=>await value()===initial,'scaled editor')
  await idle()
  const enlargedFont=await sampleEditor()
  assert.equal(baselineFont.font,13)
  assert.equal(enlargedFont.font,26)
  assert.equal(enlargedFont.line,baselineFont.line*2)
  assert.equal(enlargedFont.id,baselineFont.id)
  assert.ok(enlargedFont.ink>baselineFont.ink*1.5 && enlargedFont.inkHeight>baselineFont.inkHeight*1.4,
    'actual editor ink must visibly grow '+JSON.stringify({baselineFont,enlargedFont}))
  await focus()
  await selection(1,6)
  await cdp('Input.insertText',{text:'漢'})
  await until(async()=>await value()==='A漢中אב','scaled native edit')
  result.push('200% retained field metrics, visible ink, unclipped line and native edit')
  const status=await evaluate("document.querySelector('#status').textContent")
  const adapter=await evaluate('window.testAdapter??null')
  if(lane==='editor-gpu') assert.equal(adapter?.isFallbackAdapter,false)
  assert.equal(status,'Vein / Blood Wasm / '+(lane==='editor-gpu'?'WebGPU':'Canvas 2D'))
  await evaluate("window.dispatchEvent(new PageTransitionEvent('pagehide',{persisted:false}))")
  assert.equal(await value(),null)
  console.log(JSON.stringify({lane,status,adapter,result,fontScale:{baselineFont,enlargedFont},browserAX:true,physicalScreenReader:false,physicalIME:false}))
}
