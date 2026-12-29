from struct import pack_into as p
import hashlib,subprocess
h=lambda b:hashlib.sha256(b).digest()
def check(kind=0,sector=2048,name=b'vendor',count=1,corrupt=None):
 b=bytearray(14000)
 p('<II32xIII',b,4096,0x616c4467,52,65536,2,4096)
 b[4104:4136]=h(b[4096:4148])
 t=12544
 p('<36sIII',b,t,name,1,0,count)
 p('<QIQI',b,t+52,1441759232//512,kind,sector,0)
 p('<36s',b,t+76+24,b'super')
 p('<IHHI32xI32s',b,12288,0x414c5030,10,2,256,140,h(b[t:t+140]))
 p('<III III 12x III',b,12288+80,0,1,52,52,1,24,76,1,64)
 b[12300:12332]=h(b[12288:t])
 if corrupt:b[corrupt]^=1
 open('./test-lp.bin','wb').write(b)
 return int(subprocess.check_output(['./test-lp','./test-lp.bin']))
assert check()==1048576
assert not any([check(kind=1),check(count=2),check(sector=0),check(sector=2**63),check(name=b'other'),check(corrupt=4104),check(corrupt=12300),check(corrupt=12544)])
print('9 LP tests passed')
# Generate synthetic metadata for a VM-only mock super. No device data.
assert check()==1048576
