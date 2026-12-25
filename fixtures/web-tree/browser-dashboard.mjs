import assert from 'node:assert/strict'
import {setTimeout as delay} from 'node:timers/promises'
import {performance} from 'node:perf_hooks'

export async function checkDashboard({cdp,evaluate,until,url,lane,target}) {
  await cdp('Page.enable')
  await cdp('Page.addScriptToEvaluateOnNewDocument',{source:`
    const instantiate=WebAssembly.instantiate.bind(WebAssembly)
    WebAssembly.instantiate=async(...args)=>{
      const r=await instantiate(...args), e=r.instance.exports
      if(!e.web_managed_word)return r
      const env={...e}, w=window.dashboardWitness={steps:0,receipts:0,counts:[0,0,0],peak:0,edits:[],
        word:i=>Number(e.web_managed_word(w.handle,w.epoch,i)), bytes:()=>e.memory.buffer.byteLength}
      env.open_surface=(...a)=>{const h=e.open_surface(...a);w.handle=h;w.epoch=a[3];return h}
      env.step_surface=(...a)=>{w.steps++;const ok=e.step_surface(...a)
        if(ok===1){const d=new DataView(e.memory.buffer,a[9],128)
          for(const [i,o] of [44,8,20].entries())w.counts[i]=Math.max(w.counts[i],d.getUint32(o,true))
          w.peak=Math.max(w.peak,e.memory.buffer.byteLength)
        } return ok}
      env.edit_surface=(...a)=>{const ok=e.edit_surface(...a);w.edits.push([a[5],ok]);return ok}
      env.web_receipt=(...a)=>{const ok=e.web_receipt(...a);if(ok&&a[4])w.receipts++;return ok}
      return {module:r.module,instance:{exports:env}}
    }
    if(navigator.gpu){const get=navigator.gpu.requestAdapter.bind(navigator.gpu)
      navigator.gpu.requestAdapter=async(...a)=>{const adapter=await get(...a)
        if(adapter)window.dashboardAdapter={fallback:adapter.info.isFallbackAdapter,vendor:adapter.info.vendor}
        return adapter}}
  `})
  const gpu=lane==='dashboard-gpu'
  await cdp('Emulation.setDeviceMetricsOverride',{width:900,height:1200,deviceScaleFactor:1,mobile:false})
  const started=performance.now()
  await cdp('Page.navigate',{url:url+'/dashboard.html?backend='+(gpu?'gpu':'canvas')})
  const snap=()=>evaluate(`(()=>{const w=window.dashboardWitness
    return w&&w.handle?{words:Array.from({length:13},(_,i)=>w.word(i)),steps:w.steps,receipts:w.receipts,counts:w.counts,peak:w.peak,bytes:w.bytes(),edits:w.edits,status:document.querySelector('#status').textContent,counter:document.querySelector('#counter').textContent,adapter:window.dashboardAdapter??null}:null})()`)
  const ready=()=>until(async()=>{const s=await snap();return s?.counter.includes('at rest')&&s.status.includes(gpu?'WebGPU':'Canvas 2D')&&s},'dashboard composed')
  try{await ready()}catch(err){console.error(await evaluate('document.body.innerText'));throw err}
  const cold=performance.now()-started, initial=await snap()
  assert.ok(cold<=30000)
  if(gpu)assert.equal(initial.adapter?.fallback,false)
  assert.equal(initial.words[0],100000)
  const ax=async()=> (await cdp('Accessibility.getFullAXTree')).nodes.filter(n=>!n.ignored)
  const role=(nodes,r,n)=>nodes.find(x=>x.role?.value===r&&(n===undefined||x.name?.value===n))
  const base=await ax(), list=role(base,'listbox','Records')
  assert.ok(list);assert.ok(role(base,'alert'),'native board alert in actual AX')
  assert.ok(base.some(n=>n.role?.value==='option'&&n.parentId===list.nodeId))
  const key=async(key,code)=>{await cdp('Input.dispatchKeyEvent',{type:'keyDown',key,code:key,windowsVirtualKeyCode:code});await cdp('Input.dispatchKeyEvent',{type:'keyUp',key,code:key,windowsVirtualKeyCode:code})}
  const button=async(name)=>{assert.ok(await evaluate(`(()=>{const n=[...document.querySelectorAll('#surface button')].find(n=>n.ariaLabel===${JSON.stringify(name)});if(!n)return false;n.click();return true})()`),name);try{await ready()}catch(err){console.error(name,await evaluate('document.body.innerText'),await snap());throw err}}
  const focus=async(selector)=>{assert.ok(await evaluate(`(()=>{const n=document.querySelector(${JSON.stringify(selector)});if(!n)return false;n.focus({preventScroll:true});return document.activeElement===n})()`));await ready()}
  const active=()=>evaluate('document.activeElement?.ariaLabel')
  const val=()=>evaluate("document.querySelector('#access-overlay input')?.value??null")
  await cdp('Page.bringToFront');await key('Tab',9);await until(()=>evaluate('document.hasFocus()'),'active dashboard')
  assert.ok(await evaluate("[...document.querySelectorAll('#access button')].some(n=>n.ariaLabel==='All records')"))
  await button('Request record 55555')
  const request=await snap()
  await cdp('Emulation.setDeviceMetricsOverride',{width:390,height:1200,deviceScaleFactor:2,mobile:false})
  await until(async()=>{const s=await snap();return s?.receipts>request.receipts&&s.counter.includes('at rest')},'responsive resize composed')
  assert.equal((await snap()).words[2],request.words[2])
  assert.ok(await evaluate("[...document.querySelectorAll('#access button')].some(n=>n.ariaLabel==='Navigation')"))
  await button('Complete request');assert.equal((await snap()).words[5],4)
  await button('Request record 55555')
  await until(async()=> (await snap()).words[5]===1,'pending actual list request')
  await button('Inspect');await until(async()=>await evaluate("[...document.querySelectorAll('#access-overlay button')].some(n=>n.ariaLabel==='Open detail')"),'anchored menu')
  await button('Open detail');await until(async()=>await val()==='','modal editor entered')
  assert.equal(await evaluate("document.querySelector('#access').inert"),true)
  assert.equal((await snap()).words[4],0)
  const dialog=await ax(), textbox=role(dialog,'textbox','Query'), slider=role(dialog,'slider','Threshold'), alert=role(dialog,'alert')
  assert.ok(role(dialog,'dialog'));assert.ok(textbox);assert.ok(slider);assert.ok(alert)
  assert.ok(!role(dialog,'listbox','Records'),'base list not exposed during modal')
  assert.equal(slider.description?.value,'Set threshold')
  await focus('#access-overlay input')
  await cdp('Input.imeSetComposition',{text:'にほ',selectionStart:2,selectionEnd:2})
  await until(async()=>await val()==='にほ','native modal preedit')
  await cdp('Input.insertText',{text:'日本'})
  await until(async()=>await val()==='日本','native modal commit')
  await ready();assert.ok((await snap()).edits.some(([op,ok])=>op===8&&ok))
  await cdp('Input.imeSetComposition',{text:'取消',selectionStart:2,selectionEnd:2})
  await until(async()=>await val()==='日本取消','second preedit')
  await cdp('Input.imeSetComposition',{text:'',selectionStart:0,selectionEnd:0})
  await until(async()=>await val()==='日本','IME cancellation')
  await evaluate("window.oldQuery=document.querySelector('#access-overlay input')")
  await focus('#access-overlay [role=slider]')
  await evaluate("window.savedHint=document.querySelector('#access-overlay [role=alert]');window.savedHint.remove()")
  await key('ArrowRight',39);await delay(150)
  assert.equal(await evaluate("document.querySelector('#access-overlay [role=slider]').getAttribute('aria-valuenow')"),'5','missing actual alert relation refuses range action')
  await evaluate("document.querySelector('#access-overlay').append(window.savedHint)")
  await key('ArrowRight',39)
  await until(()=>evaluate("document.querySelector('#access-overlay [role=slider]').getAttribute('aria-valuenow')==='8'"),'typed range movement')
  await button('Options')
  const nested=await ax();assert.ok(role(nested,'listbox'));assert.ok(role(nested,'option','Second'))
  await focus('#access-overlay [role=option][aria-label=First]');await key('ArrowDown',40)
  await until(async()=>await active()==='Second','nested keyboard skips disabled')
  await key('Enter',13);await until(()=>evaluate("document.querySelector('#access-overlay [aria-label=Second]').getAttribute('aria-selected')==='true'"),'real nested choice')
  await key('Escape',27);await ready()
  assert.equal(await val(),'日本','same Tree editor survives nested closure')
  await key('Escape',27);await ready();assert.equal(await val(),null)
  const editsBefore=(await snap()).edits.length
  await evaluate("oldQuery.value='stale';oldQuery.dispatchEvent(new InputEvent('input',{data:'stale',inputType:'insertText',bubbles:true}))")
  assert.equal((await snap()).edits.length,editsBefore,'retired modal editor cannot route')
  await key('Escape',27);await ready()
  assert.equal(await evaluate("document.querySelector('#access').inert"),false)
  await button('Complete request');assert.equal((await snap()).words[5],4)
  await button('Request record 55555');await button('Complete request')
  await until(async()=> (await snap()).words[4]===55555,'fresh actual keyed activation after modal canceled old request')
  await button('Measure realized rows')
  assert.ok((await snap()).words[6]>0)
  // Same frozen dashboard resource and scroll-to-observed-DOM envelope.
  const point=()=>evaluate(`(()=>{const n=[...document.querySelectorAll('#access [role=option]')];const r=n[Math.floor(n.length/2)].getBoundingClientRect();return {x:Math.round(r.x+r.width/2),y:Math.round(r.y+r.height/2)}})()`)
  const scrolls=[]
  for(let i=0;i<20;i++){
    const p=await point(), before=await snap(), t=performance.now()
    await cdp('Input.dispatchMouseEvent',{type:'mouseMoved',...p})
    await cdp('Input.dispatchMouseEvent',{type:'mouseWheel',...p,deltaX:0,deltaY:96})
    await until(async()=>{const s=await snap();return s?.words[2]!==before.words[2]&&s.counter.includes('at rest')},'dashboard actual wheel')
    scrolls.push(performance.now()-t)
  }
  scrolls.sort((a,b)=>a-b);const p95=scrolls[Math.ceil(scrolls.length*.95)-1]
  assert.ok(p95<=200)
  // Actual browser touch pointer events over the same list, not a mouse wheel
  // simulation. This is a desktop CDP emulated touch, not a physical phone.
  await cdp('Emulation.setDeviceMetricsOverride',{width:390,height:1200,deviceScaleFactor:2,mobile:true})
  await ready()
  await cdp('Emulation.setTouchEmulationEnabled',{enabled:true,maxTouchPoints:1})
  const p=await evaluate(`(()=>{const n=[...document.querySelectorAll('#access [role=option]')];const r=n[Math.floor(n.length/2)].getBoundingClientRect();return {x:Math.round(r.x+r.width/2),y:Math.round(r.y+r.height/2)}})()`)
  const before=await snap()
  await cdp('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[p]})
  for(let j=1;j<=4;j++)await cdp('Input.dispatchTouchEvent',{type:'touchMove',touchPoints:[{x:p.x,y:p.y-j*12}]})
  await cdp('Input.dispatchTouchEvent',{type:'touchEnd',touchPoints:[]})
  await until(async()=>{const s=await snap();return s?.words[2]!==before.words[2]&&s.counter.includes('at rest')},'actual emulated touch scroll')
  const after=await snap()
  assert.equal(after.words[4],55555,'scroll must not activate row')
  assert.ok(after.words[1]<=32&&after.counts[0]<=128&&after.counts[1]<=512&&after.counts[2]<=128)
  assert.ok(after.peak<=256*1024*1024&&after.peak-initial.bytes<=16*1024*1024)
  await delay(200);assert.equal((await snap()).steps,after.steps,'settled idle')
  console.log(JSON.stringify({lane,initial,after,cold,p95,scrolls,baseAX:true,modalAX:true,edit:'native IME',nestedChoice:true,touchEmulated:true,physicalAT:'BLOCKED'}))
}
