import assert from 'node:assert/strict'
import {setTimeout as delay} from 'node:timers/promises'

export async function runRouting({lane,server,cdp,evaluate,until,list}) {
  const url = 'http://127.0.0.1:'+server.address().port+'/routing.html?backend='+(lane==='routing-gpu'?'gpu':'canvas')
  if(lane==='routing-gpu') {
    await cdp('Page.enable')
    await cdp('Page.addScriptToEvaluateOnNewDocument',{source:`if(navigator.gpu){const request=navigator.gpu.requestAdapter.bind(navigator.gpu);navigator.gpu.requestAdapter=async (...args)=>{const adapter=await request(...args);if(adapter)window.routeAdapter={vendor:adapter.info.vendor,architecture:adapter.info.architecture,isFallbackAdapter:adapter.info.isFallbackAdapter};return adapter}}`})
  }
  await cdp('Emulation.setDeviceMetricsOverride',{width:800,height:700,deviceScaleFactor:1.25,mobile:false})
  await cdp('Page.navigate',{url})
  const query = label => [...document.querySelectorAll('#surface button')].find(n => n.ariaLabel === label)
  const js = (label,body) => `(()=>{const n=(${query.toString()})(${JSON.stringify(label)});if(!n)return null;${body}})()`
  const labels = () => evaluate("[...document.querySelectorAll('#surface button')].map(n=>n.ariaLabel)")
  const point = label => evaluate(js(label,'const r=n.getBoundingClientRect();return {x:r.x+r.width/2,y:r.y+r.height/2}'))
  const focus = label => evaluate(js(label,'n.focus();return document.activeElement===n'))
  const active = () => evaluate('document.activeElement?.ariaLabel')
  const count = async n => assert.ok((await labels()).includes('Count '+n), JSON.stringify(await labels()))
  const mouse = async (type,p) => cdp('Input.dispatchMouseEvent',{type,...p,...(type==='mouseMoved'?{}:{button:'left',clickCount:1})})
  const press = async label => mouse('mousePressed',await point(label))
  const release = async label => mouse('mouseReleased',await point(label))
  const click = async label => {const p=await point(label);assert.ok(p,label);await mouse('mousePressed',p);await mouse('mouseReleased',p)}
  const key = async (key,code,modifiers=0) => {
    const windowsVirtualKeyCode={Enter:13,Space:32,Tab:9,Escape:27}[code]
    await cdp('Input.dispatchKeyEvent',{type:'keyDown',key,code,modifiers,windowsVirtualKeyCode,...(key==='Enter'?{text:'\r'}:key===' '?{text:' '}: {})})
    await cdp('Input.dispatchKeyEvent',{type:'keyUp',key,code,modifiers,windowsVirtualKeyCode})
  }
  const idle = () => until(()=>evaluate("document.querySelector('#counter')?.textContent.includes('at rest')"),'route at rest')
  const result=[]
  await until(async()=>(await labels()).includes('Count 0'),'routing controls mounted')
  await idle()
  const backend=await evaluate("document.querySelector('#status').textContent")
  assert.equal(backend,"Vein / Blood Wasm / "+(lane==='routing-gpu'?'WebGPU':'Canvas 2D'))
  const adapter=await evaluate('window.routeAdapter??null')
  if(lane==='routing-gpu') assert.equal(adapter?.isFallbackAdapter,false,'nonfallback WebGPU route required')
  // Same JavaScript task as the CSS mutation: ResizeObserver cannot yet
  // have composed the new box. Real browser DOM events must not mint input.
  async function staleGeometry(width) {
    // Establish actual engine focus via pointer press, without delivering a
    // button activation. Headless pages may initially lack document focus.
    await press('Alpha — reorder')
    await mouse('mouseMoved',{x:1,y:1})
    await mouse('mouseReleased',{x:1,y:1})
    await count(0)
    assert.equal(await active(),'Alpha — reorder')
    const snapshot=await evaluate(`(()=>{
      const surface=document.querySelector('#surface'), oldCounter=document.querySelector('#counter').textContent;
      const oldWidth=surface.getBoundingClientRect().width, oldClient=surface.clientWidth;
      const a=[...surface.querySelectorAll('button')].find(n=>n.ariaLabel==='Alpha — reorder');
      const b=[...surface.querySelectorAll('button')].find(n=>n.ariaLabel==='Beta — count');
      const inner=[...surface.querySelectorAll('button')].find(n=>n.ariaLabel==='Inner first');
      surface.style.width='${width}px';
      const rect=inner.getBoundingClientRect();
      b.focus();a.click();
      b.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
      surface.dispatchEvent(new KeyboardEvent('keydown',{key:'PageDown',bubbles:true,cancelable:true}));
      surface.dispatchEvent(new WheelEvent('wheel',{deltaY:110,clientX:rect.x+5,clientY:rect.y+5,bubbles:true,cancelable:true}));
      return {oldCounter,afterCounter:document.querySelector('#counter').textContent,
        oldWidth,oldClient,newWidth:surface.getBoundingClientRect().width,newClient:surface.clientWidth,
        labels:[...surface.querySelectorAll('button')].map(n=>n.ariaLabel)};
    })()`)
    assert.equal(snapshot.afterCounter,snapshot.oldCounter,'stale geometry routed an event before composition')
    assert.ok(snapshot.labels.includes('Count 0'),'stale geometry activated a control')
    assert.notEqual(snapshot.oldWidth,snapshot.newWidth)
    await until(()=>evaluate(`document.querySelector('#counter').textContent!==${JSON.stringify(snapshot.oldCounter)}
      && document.querySelector('#surface').getBoundingClientRect().width===${width}
      && document.querySelector('#back').width===${Math.round(width*1.25)}`),'fresh precise composition')
    await idle()
    await count(0)
    // Browser focus was changed to Beta in the stale task. It must return
    // to the live admitted Alpha before keyboard input can resume.
    try { await until(async()=>await active()==='Alpha — reorder','fresh composition reconciles denied focus',2000) } catch (err) { console.error(JSON.stringify({snapshot,active:await active(),body:await evaluate('document.body.innerText'),labels:await labels()}));throw err }
    return snapshot
  }
  const fractional=await staleGeometry(487.75)
  assert.equal(fractional.oldClient,fractional.newClient,'fractional control must fool rounded clientWidth')
  const resized=await staleGeometry(330)
  await key('Enter','Enter');await count(1)
  assert.equal((await labels())[0],'Beta — count')
  result.push('same-task old CSS (including fractional) geometry denies focus/press/key/wheel/page scroll, fresh owner activates once')
  await cdp('Page.navigate',{url})
  await until(async()=>(await labels()).includes('Count 0'),'reset after geometry qualification')
  await idle()
  const initial=await labels()
  await press('Alpha — reorder')
  await mouse('mouseMoved',{x:1,y:1})
  await mouse('mouseReleased',{x:1,y:1})
  await count(0);result.push('drag outside: no activation')
  // A semantic activation while held reorders the rows, but releasing on
  // the original coordinates cannot hit the new row owner.
  const captured=await point('Alpha — reorder')
  await mouse('mousePressed',captured)
  await evaluate(js('Alpha — reorder','n.click()'))
  await count(1)
  await mouse('mouseReleased',captured)
  await count(1)
  assert.equal((await labels())[0],initial[1])
  // Restore original orientation through a separate deliberate activation.
  await click('Alpha — reorder');await count(2)
  assert.equal((await labels())[0],initial[0])
  result.push('reorder while captured: no crossed-owner activation')
  // Resize while captured. Up on a new geometry must not activate a new owner.
  const old=await point('Alpha — reorder')
  await mouse('mousePressed',old)
  await cdp('Emulation.setDeviceMetricsOverride',{width:420,height:700,deviceScaleFactor:1.25,mobile:false})
  await until(()=>evaluate("document.querySelector('#surface').clientWidth===396 && document.querySelector('#back').width===495"),'resize')
  await mouse('mouseReleased',old)
  await count(2);result.push('resize while captured: cancelled')
  await cdp('Emulation.setDeviceMetricsOverride',{width:800,height:700,deviceScaleFactor:1.25,mobile:false})
  await until(()=>evaluate("document.querySelector('#surface').clientWidth===488 && document.querySelector('#back').width===610"),'restore size')
  await click('Alpha — reorder');await count(3)
  assert.deepEqual((await labels()).slice(0,2),[initial[1],initial[0]])
  // Real keyboard; no DOM-generated duplicate click.
  await focus('Beta — count')
  await key('Enter','Enter');await count(4)
  await key(' ','Space');await count(5)
  result.push('one action each: pointer plus Enter plus Space')
  // Mutated DOM may no longer claim the same composed owner.
  await evaluate(js('Beta — count',"n.ariaLabel='Other';n.click();n.ariaLabel='Beta — count'"))
  await count(5);result.push('mismatched DOM semantic action denied')
  // No global keyboard capture. An outside button gets its native action.
  await evaluate("window.outsideCount=0;const b=document.createElement('button');b.id='outside-test';b.textContent='Outside';b.onclick=()=>window.outsideCount++;document.body.append(b);b.focus()")
  assert.equal(await evaluate('document.activeElement.id'),'outside-test')
  await key('Enter','Enter')
  assert.equal(await evaluate('window.outsideCount'),1)
  await count(5)
  await evaluate("document.querySelector('#outside-test').remove()")
  result.push('outside native keyboard action unaffected')
  await press('Beta — count')
  await evaluate("window.dispatchEvent(new Event('blur'))")
  await release('Beta — count');await count(5)
  result.push('focus loss cancels capture')
  // CDP touch tap, not a JavaScript click.
  const tp=await point('Beta — count')
  await cdp('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[tp]})
  await cdp('Input.dispatchTouchEvent',{type:'touchEnd',touchPoints:[]})
  await count(6);result.push('real CDP touch tap')
  await cdp('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[tp]})
  await cdp('Input.dispatchTouchEvent',{type:'touchCancel',touchPoints:[]})
  await count(6);result.push('real CDP touch cancel')
  // Controlled visibility transition; native hidden scheduling is separately #69.
  await press('Beta — count')
  await evaluate("Object.defineProperty(document,'visibilityState',{configurable:true,value:'hidden'});document.dispatchEvent(new Event('visibilitychange'))")
  await release('Beta — count')
  await evaluate("delete document.visibilityState;document.dispatchEvent(new Event('visibilitychange'))")
  await until(()=>evaluate("document.querySelector('#counter').textContent.includes('at rest')"),'synthetic foreground re-composed')
  await count(6);result.push('synthetic visibility event cancels held pointer')
  // Activate a second real target in the same private Chrome. Headless
  // versions that cannot transition document visibility retain the explicit
  // synthetic lane above rather than claiming a physical hidden-tab pass.
  let realTabHidden = false
  await press('Beta — count')
  const auxiliary = await cdp('Target.createTarget',{url:'about:blank',background:false})
  try {
    await cdp('Target.activateTarget',{targetId:auxiliary.targetId})
    for(let i=0;i<10;i++) {
      if(await evaluate("document.visibilityState==='hidden'")) { realTabHidden=true;break }
      await delay(50)
    }
  } finally {
    await cdp('Target.activateTarget',{targetId:list[0].id})
    await cdp('Target.closeTarget',{targetId:auxiliary.targetId})
  }
  if(realTabHidden) {
    await until(()=>evaluate("document.visibilityState==='visible'"),'tab visible again')
    await release('Beta — count')
    await count(6)
    result.push('actual tab hide and reactivate cancels held pointer')
  } else {
    await evaluate("window.dispatchEvent(new Event('blur'))")
    await release('Beta — count')
    await count(6)
    result.push('actual headless tab switch did not hide document; hidden test remains synthetic')
  }
  // Portal anchored within the inner clip is clickable outside that clip.
  await click('Peek');await until(async()=>(await labels()).includes('Portal action'),'portal mounted')
  await click('Portal action');await count(7);result.push('anchored portal action escapes clipped inner scroll')
  // Wheel scroll remaining delta should continue through outer viewport.
  const before=await point('Outer marker')
  const wheelAt=await point('Inner first')
  await evaluate("document.querySelector('#surface').addEventListener('wheel',e=>window.dispatchedWheel=[e.deltaY,e.deltaMode],{capture:true,once:true})")
  await cdp('Input.dispatchMouseEvent',{type:'mouseWheel',...wheelAt,deltaX:0,deltaY:110})
  await idle()
  const after=await point('Outer marker')
  // CDP's injection may be scaled by the browser's DPR. Compare to the actual
  // DOM logical delta, then to the fixture's independent 60pt inner capacity.
  const [wheelDelta,wheelMode]=await evaluate('window.dispatchedWheel')
  assert.equal(wheelMode,0)
  assert.ok(wheelDelta>60 && wheelDelta<=116)
  assert.ok(before&&after&&Math.abs(before.y-after.y-(wheelDelta-60))<1, JSON.stringify({before,after,wheelDelta,labels:await labels()}))
  result.push('nested wheel residual: exact delivered delta minus inner capacity')
  // Keyboard modal activation, Tab trap, stale detached DOM refusal, and focus restore.
  // A physical press on the old background coordinate only dismisses the
  // modal; its matching release cannot activate that background control.
  const backgroundPoint=await point('Alpha — reorder')
  await click('Open modal')
  await until(()=>evaluate("document.querySelector('#access').inert"),'modal before outside dismissal')
  await mouse('mousePressed',backgroundPoint)
  await mouse('mouseReleased',backgroundPoint)
  await until(()=>evaluate("!document.querySelector('#access').inert"),'modal outside dismissal')
  await count(7)
  result.push('outside modal dismissal consumes its matching release')
  assert.ok(await focus('Open modal'))
  await evaluate("window.staleBackground=document.querySelector('#access button')")
  await key('Enter','Enter')
  await until(()=>evaluate("document.querySelector('#access-overlay')?.getAttribute('aria-modal')==='true'"),'modal')
  await idle()
  assert.equal(await evaluate("document.querySelector('#access').inert"),true)
  await evaluate("window.staleBackground.click()")
  const firstModalFocus=await active()
  assert.ok(['Nested modal','Close modal','Retire opener'].includes(firstModalFocus))
  await key('Tab','Tab')
  const nextModalFocus=await active()
  assert.ok(['Nested modal','Close modal','Retire opener'].includes(nextModalFocus))
  assert.notEqual(nextModalFocus,firstModalFocus)
  await key('Tab','Tab',8)
  assert.equal(await active(),firstModalFocus)
  await focus('Nested modal');await key('Enter','Enter')
  await until(async()=>(await labels()).includes('Close inner'),'nested modal')
  assert.ok(!(await labels()).includes('Close modal'))
  await idle()
  await key('Tab','Tab')
  assert.equal(await active(),'Close inner')
  await key('Escape','Escape')
  await until(async()=>(await labels()).includes('Close modal'),'inner escape')
  await key('Escape','Escape')
  await until(()=>evaluate("!document.querySelector('#access').inert"),'outer escape')
  await idle()
  await until(async()=>await active()==='Open modal','live opener focus restored')
  await count(7);result.push('nested modal Escape/trapped Tab/disabled background/live restore')
  await click('Open modal')
  await until(async()=>(await labels()).includes('Retire opener'),'reopened modal')
  await click('Retire opener')
  await idle()
  assert.ok(!(await labels()).includes('Open modal'))
  assert.notEqual(await active(),'Open modal')
  await count(7);result.push('retired opener cannot recover focus')
  // Fresh isolated page: a touch drag scrolls rather than activating its starting button.
  await cdp('Page.navigate',{url})
  await until(async()=>(await labels()).includes('Count 0'),'fresh touch fixture')
  await idle()
  const startTouch=await point('Inner first')
  const marker0=await point('Outer marker')
  await evaluate("window.touchYs=[];const s=document.querySelector('#surface');for(const kind of ['pointerdown','pointermove'])s.addEventListener(kind,e=>{if(e.pointerType==='touch')window.touchYs.push(e.clientY)},{capture:true})")
  await cdp('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[startTouch]})
  await cdp('Input.dispatchTouchEvent',{type:'touchMove',touchPoints:[{x:startTouch.x,y:startTouch.y-110}]})
  await cdp('Input.dispatchTouchEvent',{type:'touchEnd',touchPoints:[]})
  await idle()
  await count(0)
  const marker1=await point('Outer marker')
  const touchYs=await evaluate('window.touchYs'), touchDelta=touchYs[0]-touchYs.at(-1)
  assert.ok(touchDelta>60&&touchDelta<=116,JSON.stringify(touchYs))
  assert.ok(marker0&&marker1&&Math.abs(marker0.y-marker1.y-(touchDelta-60))<1,JSON.stringify({marker0,marker1,touchDelta,labels:await labels()}))
  result.push('touch drag uses same residual and never activates button')
  await evaluate("window.dispatchEvent(new PageTransitionEvent('pagehide',{persisted:false}))")
  assert.deepEqual(await labels(),[])
  console.log(JSON.stringify({lane,backend,adapter,realTabHidden,result,geometryGate:{fractional,resized},wheelDelta,wheelOuterDelta:before.y-after.y,touchDelta,touchOuterDelta:marker0.y-marker1.y,browserComposed:true,physicalScanout:false}))
}
