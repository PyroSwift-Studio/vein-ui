import assert from 'node:assert/strict'
export function mutateExport(bytes, name, replacement) {
  const src = new Uint8Array(bytes)
  let at=8, exportIndex=-1, code=null
  const uleb = (arr, p) => { let value=0, shift=0,b; do { b=arr[p++]; value+=(b&127)*2**shift; shift+=7 } while(b&128); return [value,p] }
  const leb = value => { const a=[]; do { let b=value&127; value=Math.floor(value/128); if(value)b|=128; a.push(b) } while(value); return Buffer.from(a) }
  while(at<src.length) {
    const start=at, id=src[at++]; let len; [len,at]=uleb(src,at)
    const end=at+len
    if(id===7) {
      let count,p; [count,p]=uleb(src,at)
      for(let i=0;i<count;i++) {
        let n; [n,p]=uleb(src,p)
        const key=new TextDecoder().decode(src.subarray(p,p+n)); p+=n
        const kind=src[p++]; let idx; [idx,p]=uleb(src,p)
        if(key===name && kind===0) exportIndex=idx
      }
    }
    if(id===10) code={start,at,end}
    at=end
  }
  assert.ok(exportIndex>=0 && code)
  let count,p; [count,p]=uleb(src,code.at)
  const bodies=[leb(count)]
  for(let i=0;i<count;i++) {
    let len; [len,p]=uleb(src,p)
    if(i===exportIndex) bodies.push(leb(replacement.length),Buffer.from(replacement))
    else bodies.push(leb(len),Buffer.from(src.subarray(p,p+len)))
    p+=len
  }
  assert.equal(p,code.end)
  const payload=Buffer.concat(bodies)
  const result=Buffer.concat([Buffer.from(src.subarray(0,code.start)),Buffer.from([10]),leb(payload.length),payload,Buffer.from(src.subarray(code.end))])
  assert.equal(WebAssembly.validate(result),true)
  return result
}
