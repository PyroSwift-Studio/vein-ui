import assert from 'node:assert/strict'

export function corruptExport(bytes, name, argc, pointerArg, offset, value, opcode) {
  const src = new Uint8Array(bytes)
  const read = (arr,p) => { let v=0,s=0,b; do { b=arr[p++]; v+=(b&127)*2**s;s+=7 } while(b&128); return [v,p] }
  const leb = v => { const a=[]; do { let b=v&127;v=Math.floor(v/128);if(v)b|=128;a.push(b) } while(v);return a }
  const sleb = v => { const a=[]; do { let b=v&127;v>>=7;const done=(v===0 && !(b&64))||(v===-1&&(b&64));if(!done)b|=128;a.push(b);if(done)break } while(true); return a }
  let at=8, original=-1, functionTypes=[], exp=[], sections=[]
  while (at<src.length) {
    const id=src[at++]; let len; [len,at]=read(src,at)
    const payload=src.subarray(at,at+len); sections.push({id,payload}); at+=len
    if(id===3) {
      let count,p;[count,p]=read(payload,0)
      for(let i=0;i<count;i++){let type;[type,p]=read(payload,p);functionTypes.push(type)}
      assert.equal(p,payload.length)
    }
    if(id===7) {
      let count,p;[count,p]=read(payload,0)
      for(let i=0;i<count;i++){
        let n;[n,p]=read(payload,p);const key=payload.subarray(p,p+n);p+=n
        const kind=payload[p++]; let index;[index,p]=read(payload,p)
        if(new TextDecoder().decode(key)===name && kind===0) original=index
        exp.push({key,kind,index})
      }
      assert.equal(p,payload.length)
    }
  }
  // This fixture proves zero imports above, so defined and export indices match.
  assert.ok(original>=0 && original<functionTypes.length)
  const wrapper=functionTypes.length
  const body=[0,...Array.from({length:argc},(_,i)=>[0x20,...leb(i)]).flat(),0x10,...leb(original),0x20,...leb(pointerArg),0x41,...sleb(value),opcode,0,...leb(offset),0x0b]
  const replacement=sections.map(({id,payload})=>{
    if(id===3) payload=Buffer.from([...leb(wrapper+1),...functionTypes.flatMap(leb),...leb(functionTypes[original])])
    if(id===7) payload=Buffer.from([...leb(exp.length),...exp.flatMap(({key,kind,index})=>[...leb(key.length),...key,kind,...leb(kind===0 && index===original && new TextDecoder().decode(key)===name?wrapper:index)])])
    if(id===10) {
      const [count,p]=read(payload,0);assert.equal(count,wrapper)
      payload=Buffer.concat([Buffer.from(leb(count+1)),Buffer.from(payload.subarray(p)),Buffer.from(leb(body.length)),Buffer.from(body)])
    }
    return Buffer.concat([Buffer.from([id]),Buffer.from(leb(payload.length)),Buffer.from(payload)])
  })
  const result=Buffer.concat([Buffer.from(src.subarray(0,8)),...replacement])
  assert.ok(WebAssembly.validate(result),'malformed-control wrapper must be real valid Wasm')
  return result
}
