import assert from 'node:assert/strict'
import {setTimeout as delay} from 'node:timers/promises'

// Actual production host start/RAF/timer/lifecycle; no direct Wasm stepping.
export async function checkAssetHost({cdp,evaluate,until,url,lane,target}) {
  await cdp('Page.enable')
  await cdp('Page.addScriptToEvaluateOnNewDocument',{source:`
    window.instances=0;
    const instantiate=WebAssembly.instantiate.bind(WebAssembly);
    WebAssembly.instantiate=(...args)=>{window.instances++;return instantiate(...args)};
  `})
  await cdp('Emulation.setDeviceMetricsOverride',{width:800,height:700,deviceScaleFactor:1,mobile:false})
  await cdp('Emulation.setEmulatedMedia',{features:[{name:'prefers-reduced-motion',value:'no-preference'}]})
  await cdp('Page.navigate',{url:url+'/asset-host.html?backend='+(lane==='asset-host-gpu'?'gpu':'canvas')})
  await until(()=>evaluate("document.querySelector('#status').textContent.includes('Vein / Blood Wasm') && document.querySelector('#counter').textContent.includes('waiting')"),'actual asset timer waiting')
  const status=await evaluate("document.querySelector('#status').textContent")
  assert.match(status,lane==='asset-host-gpu'?/WebGPU/:/Canvas 2D/)
  const counter=()=>evaluate("document.querySelector('#counter').textContent")
  const serial=async()=>Number((await counter()).split(' ')[0])
  const rgb=async()=>{
    const shot=await cdp('Page.captureScreenshot',{format:'png',fromSurface:true})
    return evaluate(`(async()=>{
      const r=document.querySelector('#surface').getBoundingClientRect()
      const img=await createImageBitmap(await (await fetch('data:image/png;base64,${shot.data}')).blob())
      const c=new OffscreenCanvas(img.width,img.height),ctx=c.getContext('2d');ctx.drawImage(img,0,0)
      return Array.from(ctx.getImageData(Math.floor(r.x+24),Math.floor(r.y+8),1,1).data).slice(0,3)
    })()`)
  }
  const colors=new Set()
  const start=await serial()
  for(let i=0;i<20 && colors.size<2;i++) {
    const [r,g,b]=await rgb()
    if(r>200&&g<40&&b<40)colors.add('red')
    if(g>200&&r<40&&b<40)colors.add('green')
    await delay(17)
  }
  assert.deepEqual([...colors].sort(),['green','red'],'actual animated GIF pixels observed')
  assert.ok(await serial()>start,'host timer advanced independent of manual input')
  await evaluate("window.liveCanvas=document.querySelector('#back')")
  const auxiliary=await cdp('Target.createTarget',{url:'about:blank',background:false})
  await cdp('Target.activateTarget',{targetId:auxiliary.targetId})
  await until(()=>evaluate("document.visibilityState==='hidden' && document.querySelector('#counter').textContent.includes('suspended')"),'asset hidden suspension')
  const hidden=await counter()
  await delay(300);assert.equal(await counter(),hidden,'no hidden asset deadline scheduling')
  await cdp('Target.activateTarget',{targetId:target})
  await cdp('Target.closeTarget',{targetId:auxiliary.targetId})
  await until(()=>evaluate("document.visibilityState==='visible' && document.querySelector('#counter').textContent.includes('waiting')"),'asset timer resumed')
  assert.equal(await evaluate("window.instances===1&&window.liveCanvas===document.querySelector('#back')"),true)
  const resumed=await serial()
  await until(async()=>await serial()>resumed,'asset deadline resumed after hide')
  await cdp('Emulation.setEmulatedMedia',{features:[{name:'prefers-reduced-motion',value:'reduce'}]})
  await until(()=>evaluate("document.querySelector('#counter').textContent.includes('at rest')"),'reduced motion poster idle')
  const reduced=await counter()
  const poster=await rgb()
  assert.ok(poster[0]>200&&poster[1]<40&&poster[2]<40,'poster is red')
  await delay(300);assert.equal(await counter(),reduced,'reduced motion no deadline churn')
  await cdp('Emulation.setEmulatedMedia',{features:[{name:'prefers-reduced-motion',value:'no-preference'}]})
  await until(()=>evaluate("document.querySelector('#counter').textContent.includes('waiting')"),'nonreduced timer resumes')
  await evaluate("window.dispatchEvent(new PageTransitionEvent('pagehide',{persisted:false}))")
  assert.equal(await evaluate("document.querySelector('#back').width"),0)
  const closed=await counter()
  await delay(150);assert.equal(await counter(),closed)
  console.log(JSON.stringify({lane,status,colors:[...colors],actualHostDeadline:true,hiddenNoFrames:true,resumedSameOwner:true,reducedPoster:poster,reducedIdle:true,closedNoFrames:true,physicalScanout:false}))
}
