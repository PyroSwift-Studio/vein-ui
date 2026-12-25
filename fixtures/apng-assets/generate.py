#!/usr/bin/env python3
"""Repeatable tiny PNG chunk fixture writer; assertions use independent literal RGBA."""
import struct, zlib
from pathlib import Path
def chunk(k, data):
    return struct.pack(">I",len(data))+k+data+struct.pack(">I",zlib.crc32(k+data))
def header(w=3,h=1):
    return chunk(b'IHDR',struct.pack(">IIBBBBB",w,h,8,6,0,0,0))
def ctl(s,w,x,n,d,dispose,blend):
    return chunk(b'fcTL',struct.pack(">IIIIIHHBB",s,w,1,x,0,n,d,dispose,blend))
def raw(*pixels):
    return zlib.compress(bytes([0])+b''.join(bytes(p) for p in pixels))
def fd(s, data): return chunk(b'fdAT',struct.pack(">I",s)+data)
sig=b'\x89PNG\r\n\x1a\n'; end=chunk(b'IEND',b'')
R=(255,0,0,255); Z=(0,0,0,0); B=(0,0,255,128); G=(0,255,0,255); M=(255,0,255,255)
def included(plays=2, wrong_seq=False, bad_data=False, count=4, bad_rect=False):
    return (sig+header()+chunk(b'acTL',struct.pack(">II",count,plays))
        +ctl(0,3,0,1,3,0,0)+chunk(b'IDAT',raw(R,R,Z))
        +ctl(1,2,1,1,0,2,1)+fd(2,raw(B,G))
        +ctl(3,2,0,1,3,1,0)+fd(4,raw(G,Z))
        +ctl(5,1,1 if not bad_rect else 3,1,3,0,0)+fd(7 if wrong_seq else 6,b'invalid' if bad_data else raw(G))+end)
def excluded():
    return sig+header()+chunk(b'acTL',struct.pack(">II",1,1))+chunk(b'IDAT',raw(M,M,M))+ctl(0,1,1,1,10,2,1)+fd(1,raw(B))+end
def split_zero():
    a=raw(R,R,Z); b=raw(G)
    return sig+header()+chunk(b'acTL',struct.pack(">II",2,1))+ctl(0,3,0,0,3,0,0)+chunk(b'IDAT',a[:5])+chunk(b'IDAT',a[5:])+ctl(1,1,1,1,7,0,0)+fd(2,b[:5])+fd(3,b[5:])+end
def long_delay():
    return sig+header()+chunk(b'acTL',struct.pack(">II",1,1))+ctl(0,3,0,65535,1,0,0)+chunk(b'IDAT',raw(R,R,Z))+end
def too_many_chunks():
    return sig+header()+chunk(b'acTL',struct.pack(">II",1,1))+ctl(0,3,0,1,3,0,0)+chunk(b'IDAT',raw(R,R,Z))+chunk(b'IDAT',b'')*256+end
fixtures={'split_zero':split_zero(),'long_delay':long_delay(),'too_many_chunks':too_many_chunks(),'apng':included(),'infinite':included(0),'bad_order':included(wrong_seq=True),'bad_data':included(bad_data=True),'bad_count':included(count=5),'too_many':included(count=65),'bad_rect':included(bad_rect=True),'excluded':excluded()}
out='namespace vein_apng_assets\n'
for k,v in fixtures.items():
    if k == 'too_many_chunks':
        repeated=chunk(b'IDAT',b'')
        pre=v[:-(256*len(repeated)+len(end))]
        def lit(a): return '['+', '.join(f'{b}u8' for b in a)+']'
        out+=f'fn {k}() -> Vec<u8> {{ let data = Vec.with_capacity_u8({len(v)}u64); data.push_bytes({lit(pre)}); for _ in 0u64..256u64 {{ data.push_bytes({lit(repeated)}) }}; data.push_bytes({lit(end)}); data }}\n'
        continue
    out+=f'fn {k}() -> Vec<u8> {{ ['+', '.join(f'{b}u8' for b in v)+'] }\n'
Path(__file__).with_name('fixture.blood').write_text(out)
