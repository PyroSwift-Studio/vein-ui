import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'
import {join} from 'node:path'
import {mutateExport} from './wasm-mutation.mjs'
import {setTimeout as delay} from 'node:timers/promises'

// Uses the same isolated Chrome/CDP fixture as Web 03. No new browser harness.
export async function checkEnvironment({cdp,evaluate,until,url,lane,dir,target}) {
  await cdp('Page.enable')
  if (lane==='environment-gpu') await cdp('Page.addScriptToEvaluateOnNewDocument',{source:`
    if(navigator.gpu){const original=navigator.gpu.requestAdapter.bind(navigator.gpu)
      navigator.gpu.requestAdapter=async (...a)=>{const adapter=await original(...a)
        if(adapter){const request=adapter.requestDevice.bind(adapter)
          adapter.requestDevice=async (...b)=>{const d=await request(...b);(window.devices??=[]).push(d);return d}}
        return adapter}}
  `})
  const ready = async () => until(()=>evaluate("document.querySelector('#status')?.textContent.includes('Vein / Blood Wasm') && document.querySelectorAll('#access button').length===2 && document.querySelector('#counter').textContent.includes('at rest')"),'environment ready')
  const viewport = (width, dpr) => cdp('Emulation.setDeviceMetricsOverride',{width,height:700,deviceScaleFactor:dpr,mobile:false})
  const counter=()=>evaluate("document.querySelector('#counter').textContent")
  const measure=()=>evaluate(`(async()=>{
    const s=document.querySelector('#surface'), r=s.getBoundingClientRect(), canvases=[...s.querySelectorAll('canvas')]
    // Independent browser-measured physical size. This observer is scoped to a single sample.
    const device=await new Promise(ok=>{const ro=new ResizeObserver(([e])=>{ro.disconnect();const b=e.devicePixelContentBoxSize?.[0];ok(b?[b.inlineSize,b.blockSize]:null)});ro.observe(s)})
    const label=document.querySelector('#labels'), data=label.getContext('2d').getImageData(0,0,label.width,label.height).data
    let ink=0;for(let i=3;i<data.length;i+=4)if(data[i])ink++
    return {dpr:devicePixelRatio,css:[r.width,r.height],device,can:canvases.map(c=>[c.width,c.height]),ink,
      keyed:window.alpha===document.querySelector('#access button'),counter:document.querySelector('#counter').textContent,status:document.querySelector('#status').textContent}
  })()`)
  await viewport(800,1)
  await cdp('Emulation.setEmulatedMedia',{features:[{name:'prefers-color-scheme',value:'dark'},{name:'prefers-reduced-motion',value:'no-preference'}]})
  await cdp('Page.navigate',{url:url+'/parity.html?backend='+(lane==='environment-gpu'?'gpu':'canvas')})
  await ready()
  const wanted=lane==='environment-gpu'?'WebGPU':'Canvas 2D'
  assert.match(await evaluate("document.querySelector('#status').textContent"),new RegExp(wanted))
  await evaluate("window.alpha=document.querySelector('#access button');window.originalCanvas=document.querySelector('#back')")
  // Same-task resize to a distinct wire extent with unchanged integer
  // clientWidth: the old semantic activation must not route.
  const staleBasis=await counter()
  const stale=await evaluate(`(()=>{
    const s=document.querySelector('#surface'), alpha=window.alpha
    s.style.width='487.75px'
    const rounded=s.clientWidth, width=s.getBoundingClientRect().width
    alpha.click()
    return {width,rounded,refused:alpha===document.querySelector('#access button')}
  })()`)
  assert.deepEqual(stale,{width:487.75,rounded:488,refused:true})
  await until(async()=>await counter()!==staleBasis,'fresh fractional geometry composed')
  await ready()
  await evaluate("window.alpha.click()")
  await until(()=>evaluate("window.alpha!==document.querySelector('#access button')"),'fresh fractional route accepted')
  await evaluate("window.alpha.click()")
  await until(()=>evaluate("window.alpha===document.querySelector('#access button')"),'restore original order')
  await evaluate("document.querySelector('#surface').style.width=''")
  await ready()
  await evaluate("document.querySelector('#surface').style.width='330.375px'")
  await until(()=>evaluate("document.querySelector('#back').width===330 || document.querySelector('#back').width===331"),'fractional CSS layout ResizeObserver')
  const fractional=await measure()
  assert.equal(fractional.css[0],330.375)
  assert.ok(fractional.device && fractional.can.every(c=>c[0]===fractional.device[0]&&c[1]===fractional.device[1]))
  assert.equal(fractional.keyed,true)
  await evaluate("document.querySelector('#surface').style.width=''")
  await until(()=>evaluate("document.querySelector('#back').width===488"),'restore CSS layout')
  const samples=[]
  for(const dpr of [1,1.25,1.5,1.75,2,3,1.25]) {
    await viewport(800,dpr)
    await delay(150)
    // CDP's emulated DPR can change without the OS monitor-change notification.
    // Inject only that notification if necessary, not the resulting dimensions.
    const notified=await evaluate(`document.querySelector('#back').width===${Math.round(488*dpr)}`)
    if(!notified) await evaluate("window.dispatchEvent(new Event('resize'))")
    try { await until(()=>evaluate(`document.querySelector('#back').width===${Math.round(488*dpr)} && document.querySelector('#counter').textContent.includes('at rest')`),'live DPR backing updated '+dpr) } catch(err) { console.error(await evaluate(`({dpr:devicePixelRatio,width:document.querySelector('#back').width,height:document.querySelector('#back').height,status:document.querySelector('#status').textContent,error:document.querySelector('#error').textContent,body:document.body.innerText})`)); throw err }
    const m=await measure()
    assert.equal(m.dpr,dpr);assert.equal(m.css[0],488);assert.equal(m.keyed,true)
    assert.ok(m.ink>20)
    assert.ok(m.can.every(c=>c[0]===Math.round(m.css[0]*dpr)&&c[1]===Math.round(m.css[1]*dpr)))
    // Chromium may report an un-emulated physical device box during CDP
    // overrides. In that case verify the actual emulated DPR extent above.
    const deviceCurrent=m.device&&Math.abs(m.device[0]-m.css[0]*dpr)<=1&&Math.abs(m.device[1]-m.css[1]*dpr)<=1
    if(deviceCurrent) assert.ok(m.can.every(c=>c[0]===m.device[0]&&c[1]===m.device[1]))
    samples.push({...m,emulatedDprNotificationInjected:!notified,deviceBoxMatchesEmulatedDpr:!!deviceCurrent})
  }
  // Responsive layout and fractional CSS extent without page reload.
  await viewport(421,2)
  await until(()=>evaluate("document.querySelector('#surface').clientWidth===397 && Math.abs(document.querySelector('#back').width-397*2)<=1"),'natural responsive resize with DPR change')
  const compact=await measure()
  assert.equal(compact.keyed,true)
  assert.equal(compact.css[0],397)
  const noWork=await counter()
  await evaluate("for(let i=0;i<5;i++)window.dispatchEvent(new Event('resize'))")
  await delay(150)
  assert.equal(await counter(),noWork,'unchanged resize neither redraws nor schedules')
  let before=await counter()
  await cdp('Emulation.setEmulatedMedia',{features:[{name:'prefers-color-scheme',value:'light'},{name:'prefers-reduced-motion',value:'reduce'},{name:'prefers-contrast',value:'more'}]})
  await until(async()=>await counter()!==before,'live theme + motion + contrast changes')
  await ready()
  before=await counter();await delay(300);assert.equal(await counter(),before)
  // True zero-size/restore exercises ResizeObserver; visibilitychange injection
  // separately exercises the document-hidden branch (not a physical hidden tab).
  await evaluate("document.querySelector('#surface').style.display='none'")
  await until(async()=>(await counter()).includes('suspended'),'zero-size suspension')
  const hidden=await counter()
  await evaluate("window.alpha.click()")
  await delay(250);assert.equal(await counter(),hidden)
  await evaluate("document.querySelector('#surface').style.display=''")
  await ready()
  assert.equal(await evaluate("window.alpha===document.querySelector('#access button')"),true)
  const auxiliary=await cdp('Target.createTarget',{url:'about:blank',background:false})
  await cdp('Target.activateTarget',{targetId:auxiliary.targetId})
  await until(()=>evaluate("document.visibilityState==='hidden' && document.querySelector('#counter').textContent.includes('suspended')"),'actual browser hidden tab')
  const docHidden=await counter()
  await evaluate("window.alpha.click()");await delay(250);assert.equal(await counter(),docHidden)
  // Native CDP lifecycle freeze/active while hidden, then foreground the exact
  // original target (active lifecycle does not itself imply visible).
  await cdp('Page.setWebLifecycleState',{state:'frozen'})
  await delay(200)
  await cdp('Page.setWebLifecycleState',{state:'active'})
  await cdp('Target.activateTarget',{targetId:target})
  await cdp('Target.closeTarget',{targetId:auxiliary.targetId})
  await until(()=>evaluate("document.visibilityState==='visible'"),'actual browser foreground tab')
  await ready()
  const lifecycle=await counter()
  assert.notEqual(lifecycle,docHidden,'freeze/resume prepares a new frame')
  await delay(300);assert.equal(await counter(),lifecycle)

  // A real device failure in GPU lane; explicit synthetic Canvas event in
  // CPU lane is only a dispatch/control test, not physical context failure.
  if(lane==='environment-gpu') await evaluate("window.devices[0].destroy()")
  else await evaluate("window.originalCanvas.dispatchEvent(new Event('contextlost'))")
  await until(()=>evaluate("document.querySelector('#status').textContent.includes('unavailable') && document.querySelectorAll('#access button').length===0"),'loss retirement')
  assert.equal(await evaluate("window.originalCanvas.width"),0)
  await evaluate("document.querySelector('#error button').click()")
  await ready()
  assert.equal(await evaluate("window.alpha!==document.querySelector('#access button') && window.originalCanvas!==document.querySelector('#back')"),true)
  if(lane==='environment-gpu') assert.equal(await evaluate("window.devices.length"),2)
  const reopened=await counter()
  await evaluate("window.alpha.click()");await delay(250);assert.equal(await counter(),reopened)
  await evaluate("window.dispatchEvent(new PageTransitionEvent('pagehide',{persisted:false}))")
  assert.equal(await evaluate("document.querySelectorAll('#access button').length"),0)
  await viewport(800,2)
  await delay(200);assert.equal(await evaluate("document.querySelectorAll('#access button').length"),0)

  // Explicit independent 200% text scale. Real client rendering, not OS
  // accessibility reader; font metrics correctness witnessed by raw test.
  await cdp('Page.navigate',{url:url+'/index.html?fontScale=1'})
  await ready()
  const inkSample=()=>evaluate(`(async()=>{const c=document.querySelector('#labels'),data=c.getContext('2d').getImageData(0,0,c.width,c.height).data;
    let ink=0;for(let i=3;i<data.length;i+=4)if(data[i])ink++;return {ink,width:c.width,height:c.height,controls:document.querySelectorAll('#access button').length}})()`)
  const baseline=await inkSample()
  await cdp('Page.navigate',{url:url+'/index.html?fontScale=2'})
  await ready()
  const enlarged=await inkSample()
  assert.ok(enlarged.ink>baseline.ink*1.4&&enlarged.controls===2)
  const priorAlpha=await evaluate("document.querySelector('#access button').dataset.id")
  await evaluate("document.querySelector('#access button').click()")
  await until(()=>evaluate(`document.querySelector('#access button').dataset.id!== '${priorAlpha}'`),'200% text still actionable')
  // A surface initially display:none has no valid logical extent. It must
  // open a suspended owner without a route, then reveal without reopening.
  const initialHidden = await cdp('Page.addScriptToEvaluateOnNewDocument',{source:`
    const hideObserver=new MutationObserver(()=>{
      const s=document.getElementById('surface')
      if(s){s.style.display='none';window.initiallyHidden=true;hideObserver.disconnect()}
    })
    hideObserver.observe(document,{childList:true,subtree:true})
    const firstInstantiate=WebAssembly.instantiate.bind(WebAssembly)
    window.instances=0
    WebAssembly.instantiate=(...a)=>{window.instances++;return firstInstantiate(...a)}
  `})
  await cdp('Page.navigate',{url:url+'/index.html'})
  await until(()=>evaluate("window.initiallyHidden && document.querySelector('#counter').textContent==='0 · suspended' && document.querySelectorAll('#access button').length===0"),'initial zero-width owner suspended, no route')
  assert.equal(await evaluate("document.querySelector('#status').textContent.includes('unavailable')"),false)
  await evaluate("window.initialCanvas=document.querySelector('#back');document.querySelector('#surface').style.display=''")
  await ready()
  assert.equal(await evaluate("window.initialCanvas===document.querySelector('#back') && window.instances===1"),true)
  await cdp('Page.removeScriptToEvaluateOnNewDocument',{identifier:initialHidden.identifier})
  // Existing raw actual trap mutation now also exercises browser start/retire/
  // reopen. The one-time wrapper substitutes only a validated disposable Wasm.
  const bad=mutateExport(await readFile(join(dir,'surface.wasm')),'step_surface',[0x00,0x00,0x0b]).toString('base64')
  await cdp('Page.addScriptToEvaluateOnNewDocument',{source:`
    const originalInstantiate=WebAssembly.instantiate.bind(WebAssembly)
    WebAssembly.instantiate=async (...args)=>{
      if(!window.injectedTrap){window.injectedTrap=true;args[0]=Uint8Array.from(atob('${bad}'),c=>c.charCodeAt(0))}
      return originalInstantiate(...args)
    }
  `})
  await cdp('Page.navigate',{url:url+'/index.html'})
  await until(()=>evaluate("window.injectedTrap && document.querySelector('#status').textContent.includes('unavailable') && document.querySelectorAll('#access button').length===0"),'actual browser Wasm trap retired')
  await evaluate("document.querySelector('#error button').click()")
  await ready()
  console.log(JSON.stringify({lane,samples,fractional,staleFractionalRoute:stale,compact,logicalText100:baseline,logicalText200:enlarged,zeroSizeSuspended:true,initialZeroSizeRevealSameHost:true,actualDocumentHidden:true,freezeResume:'actual CDP frozen/active',idleStable:true,loss:lane==='environment-gpu'?'actual GPUDevice.destroy':'injected contextlost',reopenedFresh:true,actualWasmTrapReopened:true,redundantResizeNoWork:true,postTeardownNoControls:true,physicalScanout:false}))
}
