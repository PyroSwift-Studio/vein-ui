import assert from 'node:assert/strict'
import {setTimeout as delay} from 'node:timers/promises'
import {performance} from 'node:perf_hooks'

// Instrument only the genuine browser-consumed Wasm instance. All requests and
// scrolling below enter the normal host on exact composed receipts.
export async function checkManaged({cdp,evaluate,until,url,lane,target}) {
  await cdp('Page.enable')
  await cdp('Page.addScriptToEvaluateOnNewDocument',{source:`
    const instantiate=WebAssembly.instantiate.bind(WebAssembly)
    WebAssembly.instantiate=async(...args)=>{
      const r=await instantiate(...args), e=r.instance.exports
      if(!e.web_managed_word)return r
      const env={...e}, witness=window.managedWitness={steps:0,receipts:0,counts:[0,0,0],peak:0,
        word:i=>Number(e.web_managed_word(witness.handle,witness.epoch,i)), bytes:()=>e.memory.buffer.byteLength}
      env.open_surface=(...a)=>{const h=e.open_surface(...a);witness.handle=h;witness.epoch=a[3];return h}
      env.step_surface=(...a)=>{witness.steps++;const ok=e.step_surface(...a)
        if(ok===1){const d=new DataView(e.memory.buffer,a[9],128)
          for(const [i,o] of [44,8,20].entries())witness.counts[i]=Math.max(witness.counts[i],d.getUint32(o,true))
          witness.peak=Math.max(witness.peak,e.memory.buffer.byteLength)
        } return ok}
      env.web_receipt=(...a)=>{const ok=e.web_receipt(...a);if(ok&&a[4])witness.receipts++;return ok}
      return {module:r.module,instance:{exports:env}}
    }
    if(navigator.gpu){const get=navigator.gpu.requestAdapter.bind(navigator.gpu)
      navigator.gpu.requestAdapter=async(...a)=>{const adapter=await get(...a)
        if(adapter)window.managedAdapter={fallback:adapter.info.isFallbackAdapter,vendor:adapter.info.vendor}
        return adapter}}
  `})
  const render=lane==='managed-gpu'?'WebGPU':'Canvas 2D'
  await cdp('Emulation.setDeviceMetricsOverride',{width:900,height:1000,deviceScaleFactor:1,mobile:false})
  const started=performance.now()
  await cdp('Page.navigate',{url:url+'/managed.html?backend='+(lane==='managed-gpu'?'gpu':'canvas')})
  const snapshot=()=>evaluate(`(()=>{const w=window.managedWitness
    return w&&w.handle?{words:Array.from({length:13},(_,i)=>w.word(i)),steps:w.steps,receipts:w.receipts,counts:w.counts,peak:w.peak,bytes:w.bytes(),status:document.querySelector('#status').textContent,counter:document.querySelector('#counter').textContent,adapter:window.managedAdapter??null}:null})()`)
  const ready=()=>until(async()=>{const s=await snapshot();return s?.counter.includes('at rest')&&s.status.includes(render)&&s},'managed composed')
  const waitWord=(i,w)=>until(async()=>{const s=await snapshot();return s?.counter.includes('at rest')&&s.words[i]===w&&s},'managed word '+i+'='+w)
  try {await ready()} catch(err){console.error(await evaluate('document.body.innerText'));throw err}
  const cold=performance.now()-started, initial=await snapshot()
  assert.ok(cold<=30000);assert.equal(initial.words[0],100000);assert.equal(initial.words[4],0)
  if(lane==='managed-gpu')assert.equal(initial.adapter?.fallback,false)
  async function click(name) {
    const found=await evaluate(`(()=>{const n=[...document.querySelectorAll('#access [aria-label]')].find(n=>n.getAttribute('aria-label')===${JSON.stringify(name)})
      if(!n)return false;n.click();return true})()`)
    assert.ok(found,name)
  }
  const rowNames=()=>evaluate("Array.from(document.querySelectorAll('#access [role=option]'),n=>n.ariaLabel)")
  const point=async()=>evaluate(`(()=>{const rows=[...document.querySelectorAll('#access [role=option]')];const n=rows[Math.floor(rows.length/2)];if(!n)return null;const r=n.getBoundingClientRect();return {x:r.x+r.width/2,y:r.y+r.height/2,name:n.ariaLabel}})()`)
  const inputKey=async(key,code)=>{await cdp('Input.dispatchKeyEvent',{type:'keyDown',key,code:key,windowsVirtualKeyCode:code});await cdp('Input.dispatchKeyEvent',{type:'keyUp',key,code:key,windowsVirtualKeyCode:code})}
  const ax=(await cdp('Accessibility.getFullAXTree')).nodes
  const listbox=ax.find(n=>n.role?.value==='listbox'&&n.name?.value==='Records')
  assert.ok(listbox)
  const options=ax.filter(n=>n.role?.value==='option')
  assert.ok(options.length>0&&options.length<=32&&options.every(n=>n.parentId===listbox.nodeId),'real AX owns only realized option nodes')
  const focusRow=async(name)=>{
    assert.ok(await evaluate(`(()=>{const n=[...document.querySelectorAll('#access [role=option]')].find(n=>n.ariaLabel===${JSON.stringify(name)});if(!n)return false;n.focus({preventScroll:true});return true})()`))
    await waitWord(8,Number(name.split(' ')[1]))
  }
  await cdp('Page.bringToFront')
  await inputKey('Tab',9)
  await until(()=>evaluate('document.hasFocus()'),'active browser keyboard document')
  await ready()
  const firstRows=await rowNames(), boundary=firstRows.at(-1), boundaryKey=Number(boundary.split(' ')[1]), next=boundaryKey%100===0?boundaryKey+2:boundaryKey+1
  assert.ok(!firstRows.includes('record '+next),'next option is not projected yet')
  await focusRow(boundary)
  await inputKey('ArrowDown',40)
  await waitWord(8,next)
  assert.equal(await evaluate('document.activeElement.ariaLabel'),'record '+next)
  assert.equal((await snapshot()).words[4],0)
  // Real wheel moves to the first section boundary (header record 101).
  for(let i=0;i<40&&!(await rowNames()).includes('record 100');i++){
    const before=await snapshot(),p=await point()
    await cdp('Input.dispatchMouseEvent',{type:'mouseMoved',x:p.x,y:p.y})
    await cdp('Input.dispatchMouseEvent',{type:'mouseWheel',x:p.x,y:p.y,deltaX:0,deltaY:before.words[2]>100?-96:96})
    await until(async()=>{const s=await snapshot();return s?.words[2]!==before.words[2]&&s.counter.includes('at rest')},'section boundary scroll')
  }
  await focusRow('record 100')
  await inputKey('ArrowDown',40)
  await waitWord(8,102)
  assert.equal(await evaluate('document.activeElement.ariaLabel'),'record 102')
  assert.equal((await snapshot()).words[4],0)
  const keyboardWitness={initialVisible:firstRows.length,unrealizedNext:next,headerSkipped:101,focus:102,selected:0}
  await click('Request record 55555');const requested=await waitWord(5,1)
  assert.equal(requested.words[4],0)
  await cdp('Emulation.setEmulatedMedia',{features:[{name:'prefers-color-scheme',value:'light'},{name:'prefers-reduced-motion',value:'reduce'}]})
  await until(async()=>{const s=await snapshot();return s?.receipts>requested.receipts&&s.counter.includes('at rest')},'browser environment composed')
  const changed=await snapshot()
  assert.equal(changed.words[2],requested.words[2],'keyed anchor survives environment')
  await click('Complete request');const canceled=await waitWord(5,4);assert.equal(canceled.words[4],0)
  // Real responsive/backing and visibility events invalidate an actual
  // pending collection request, not a fake pending-request stand-in.
  async function pending(){
    await click('Request record 55555');return waitWord(5,1)
  }
  let request=await pending()
  await cdp('Emulation.setDeviceMetricsOverride',{width:900,height:1000,deviceScaleFactor:2,mobile:false})
  await delay(150)
  // CDP changes actual browser DPR but may omit the OS monitor notification.
  const dprNotified=(await snapshot()).receipts>request.receipts
  if(!dprNotified)await evaluate("window.dispatchEvent(new Event('resize'))")
  await until(async()=>{const s=await snapshot();return s?.receipts>request.receipts&&s.counter.includes('at rest')},'DPR composed')
  assert.equal(await evaluate('devicePixelRatio'),2)
  const backing=await evaluate("(()=>{const s=document.querySelector('#surface');return {css:s.getBoundingClientRect().width,pixels:document.querySelector('#back').width}})()")
  assert.equal(backing.pixels,Math.round(backing.css*2))
  assert.equal((await snapshot()).words[2],request.words[2])
  await click('Complete request');assert.equal((await waitWord(5,4)).words[4],0)
  const beforeDprRestore=await snapshot()
  await cdp('Emulation.setDeviceMetricsOverride',{width:900,height:1000,deviceScaleFactor:1,mobile:false})
  await delay(150)
  if((await snapshot()).receipts===beforeDprRestore.receipts)await evaluate("window.dispatchEvent(new Event('resize'))")
  await until(async()=>{const s=await snapshot();return s?.receipts>beforeDprRestore.receipts&&s.counter.includes('at rest')},'DPR restore composed')
  request=await pending()
  await evaluate("window.widthBefore=document.querySelector('#surface').style.width;document.querySelector('#surface').style.width='432px'")
  await until(async()=>{const s=await snapshot();return s?.receipts>request.receipts&&s.counter.includes('at rest')},'actual CSS resize composed')
  assert.equal((await snapshot()).words[2],request.words[2])
  await click('Complete request');assert.equal((await waitWord(5,4)).words[4],0)
  const beforeCssRestore=await snapshot()
  await evaluate("document.querySelector('#surface').style.width=window.widthBefore")
  await until(async()=>{const s=await snapshot();return s?.receipts>beforeCssRestore.receipts&&s.counter.includes('at rest')},'CSS restore composed')
  request=await pending()
  assert.ok(await evaluate("!!(window.hiddenComplete=[...document.querySelectorAll('#access button')].find(n=>n.ariaLabel==='Complete request'))"))
  const hiddenTab=await cdp('Target.createTarget',{url:'about:blank',background:false})
  await cdp('Target.activateTarget',{targetId:hiddenTab.targetId})
  try{
    await until(()=>evaluate("document.visibilityState==='hidden'&&document.querySelector('#counter').textContent.includes('suspended')"),'real managed tab hidden')
    const hidden=await snapshot()
    await evaluate('window.hiddenComplete.click()')
    await delay(200)
    assert.equal((await snapshot()).steps,hidden.steps,'hidden pending action denied and no frame polling')
    assert.equal((await snapshot()).words[4],0)
  }finally{
    await cdp('Target.activateTarget',{targetId:target});await cdp('Target.closeTarget',{targetId:hiddenTab.targetId})
  }
  await ready()
  assert.equal((await snapshot()).words[2],request.words[2])
  await click('Complete request');assert.equal((await waitWord(5,4)).words[4],0)
  const cancellationWitness={themeMotion:true,dpr:{...backing,emulatedDpr:2,notificationInjected:!dprNotified},cssResize:true,actualHiddenTab:true,anchor:request.words[2],selection:0}
  await click('Request record 55555');await waitWord(5,1)
  await click('Complete request');const selected=await waitWord(5,3);assert.equal(selected.words[4],55555)
  await click('Measure realized rows')
  await until(async()=>{const s=await snapshot();return s?.words[6]>0&&s.counter.includes('at rest')},'measured displayed rows')
  // Measure the previous first-option edge case, not just an easy center.
  // It can be clipped to a 1/64pt sliver; the real delivered clientY may
  // quantize outside the list. Record and compare actual host wire coords.
  await evaluate(`window.wheelEdge=[];const surface=document.querySelector('#surface');surface.addEventListener('wheel',e=>{const b=surface.getBoundingClientRect(),h=Math.round(b.height*16)/16;
    wheelEdge.push({clientY:e.clientY,surfaceTop:b.top,mappedY:Math.round(16*(e.clientY-b.top)*h/b.height),listTop:managedWitness.word(10),listHeight:managedWitness.word(12)})},{capture:true})`)
  const edgeBefore=await snapshot()
  const edge=await evaluate(`(()=>{const rows=[...document.querySelectorAll('#access [role=option]')],r=rows[0].getBoundingClientRect();return {name:rows[0].ariaLabel,x:r.x+r.width/2,y:r.y+r.height/2,h:r.height,scroll:scrollY}})()`)
  await cdp('Input.dispatchMouseEvent',{type:'mouseMoved',x:edge.x,y:edge.y})
  await cdp('Input.dispatchMouseEvent',{type:'mouseWheel',x:edge.x,y:edge.y,deltaX:0,deltaY:96})
  const delivered=await until(()=>evaluate('window.wheelEdge.at(-1)??null'),'first clipped option actual wheel delivery')
  const inList=delivered.mappedY>=delivered.listTop&&delivered.mappedY<delivered.listTop+delivered.listHeight
  if(inList)await until(async()=>{const s=await snapshot();return s?.words[2]>edgeBefore.words[2]&&s.counter.includes('at rest')},'actual in-viewport clipped option wheel')
  else{await delay(200);assert.equal((await snapshot()).words[2],edgeBefore.words[2],'actual outside wire coordinate cannot scroll managed list')}
  const edgeAfter=await snapshot()
  await evaluate('scrollTo(0,'+edge.scroll+')')
  await ready()
  // A physically addressable point immediately inside the same list top must
  // route the wheel regardless of the subpixel clipped previous option.
  const inner=await evaluate(`(()=>{const r=document.querySelector('#surface').getBoundingClientRect(),top=managedWitness.word(10)/16,h=Math.round(r.height*16)/16;
    return{x:r.x+100,y:Math.ceil(r.top+top*r.height/h)+1}})()`)
  const innerBefore=await snapshot()
  await cdp('Input.dispatchMouseEvent',{type:'mouseMoved',x:inner.x,y:inner.y})
  await cdp('Input.dispatchMouseEvent',{type:'mouseWheel',x:inner.x,y:inner.y,deltaX:0,deltaY:96})
  await until(async()=>{const s=await snapshot();return s?.words[2]>innerBefore.words[2]&&s.counter.includes('at rest')},'actual interior at list top scrolls')
  const innerDelivered=await evaluate('window.wheelEdge.at(-1)')
  assert.ok(innerDelivered.mappedY>=innerDelivered.listTop&&innerDelivered.mappedY<innerDelivered.listTop+innerDelivered.listHeight)
  const edgeWitness={option:edge,delivered,inList,edgeAnchor:[edgeBefore.words[2],edgeAfter.words[2]],innerDelivered,innerAnchor:[innerBefore.words[2],(await snapshot()).words[2]]}
  const first=await snapshot(), durations=[]
  for(let i=0;i<20;i++){
    const before=await snapshot(), p=await point();assert.ok(p)
    const {x,y}=p,t=performance.now()
    await cdp('Input.dispatchMouseEvent',{type:'mouseMoved',x,y})
    await cdp('Input.dispatchMouseEvent',{type:'mouseWheel',x,y,deltaX:0,deltaY:96})
    await until(async()=>{const s=await snapshot();return s?.words[2]>before.words[2]&&s.receipts>before.receipts&&s.counter.includes('at rest')},'real wheel scroll '+i)
    durations.push(performance.now()-t)
    assert.ok((await snapshot()).words[1]<=32)
  }
  const scrolled=await snapshot(), p95=durations.slice().sort((a,b)=>a-b)[18]
  assert.ok(p95<=200,JSON.stringify(durations))
  assert.ok(scrolled.peak<=256*1024*1024);assert.ok(scrolled.bytes-initial.bytes<=16*1024*1024)
  scrolled.counts.forEach((v,i)=>assert.ok(v<=[128,512,128][i]))
  assert.ok(scrolled.words[2]>first.words[2])
  const row=await point(), key=Number(row.name.split(' ')[1])
  await cdp('Input.dispatchMouseEvent',{type:'mouseMoved',x:row.x,y:row.y})
  await cdp('Input.dispatchMouseEvent',{type:'mousePressed',button:'left',clickCount:1,x:row.x,y:row.y})
  await cdp('Input.dispatchMouseEvent',{type:'mouseReleased',button:'left',clickCount:1,x:row.x,y:row.y})
  await waitWord(4,key)
  const idle=await snapshot();await delay(350);assert.equal((await snapshot()).steps,idle.steps,'settled idle has zero work')
  console.log(JSON.stringify({lane,coldMs:cold,p95Ms:p95,initial,first,scrolled,idle,keyboardWitness,cancellationWitness,edgeWitness,browserComposed:true,physicalScanout:false}))
}
