import assert from 'node:assert/strict'
import {readFile,writeFile} from 'node:fs/promises'
const [source,out]=process.argv.slice(2)
const line=(await readFile(source,'utf8')).split('\n').find(s=>s.startsWith('fn gif()'))
assert.ok(line)
const bytes=Buffer.from([...line.matchAll(/(\d+)u8/g)].map(m=>Number(m[1])))
const loop=bytes.indexOf('NETSCAPE2.0')
assert.ok(loop>=0 && bytes[loop+11]===3 && bytes[loop+12]===1 && bytes.readUInt16LE(loop+13)===1)
bytes.writeUInt16LE(0,loop+13) // infinite loop for actual real-time host, not manual stepping
let count=0
for(let i=0;i+7<bytes.length;i++) if(bytes[i]===0x21&&bytes[i+1]===0xf9&&bytes[i+2]===4) {
  bytes.writeUInt16LE(20,i+4) // each unchanged frame lasts 200ms
  count++
}
assert.equal(count,4)
await writeFile(out,bytes)
