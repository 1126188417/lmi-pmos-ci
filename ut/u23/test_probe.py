from hashlib import sha256
from struct import pack
from probe import inspect

def digest(b):
    return sha256(b).digest()

def sample():
    g = pack('<II32sIII',0x616c4467,52,bytes(32),65536,2,4096)
    t = pack('<36sIIIIQIQI',b'vendor',0,0,1,0,8192,0,1024,0)
    h = pack('<IHHI32sI32s12I',0x414c5030,10,0,128,bytes(32),len(t),digest(t),
             0,1,52,52,1,24,76,0,48,76,0,64)
    raw = bytearray(600000)
    raw[4096:4148] = g[:8]+digest(g)+g[40:]
    raw[12288:12288+128+len(t)] = h[:12]+digest(h)+h[44:]+t
    raw[525368:525370]=b'\x53\xef'
    return raw

if __name__=='__main__':
    for pos in [0,4096,4112,12288,12300,12416]:
        data=sample()
        data[pos]^=1
        try:
            r=inspect(lambda o,n:bytes(data[o:o+n]), 10**7)
        except ValueError:
            assert pos
        else:
            assert pos==0 and r['vendor']==dict(bytes=4194304,extents=1,fs_hint='ext family')
    print('6 LP tests passed')
