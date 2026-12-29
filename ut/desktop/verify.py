"""Verify the assembled boot layout and sparse filesystem size, not phone hardware."""
from pathlib import Path
import gzip
import struct
import sys
import zlib

out, build = map(Path,sys.argv[1:])
b=(out/'boot.img').read_bytes()
assert b[:8]==b'ANDROID!'
assert struct.unpack_from('<II',b,36)==(4096,2)
assert len(b)<134217728
assert [struct.unpack_from('<I',b,p)[0] for p in (12,20,32,1652)]==[32768,134217728,256,150994944]
o=4096
for pos,name in [(8,'kernel'),(16,'ram.gz'),(1648,'lmi.dtb')]:
    n=struct.unpack_from('<I',b,pos)[0]
    assert b[o:o+n]==(build/name).read_bytes()
    o+=(n+4095)//4096*4096
assert o==len(b)
cmd=(b[64:576]+b[608:1632]).split(b'\0')[0].decode()
assert 'datapart=/dev/sda34' in cmd
assert 'systempart=' not in cmd
z=zlib.decompressobj(31)
assert z.decompress((build/'kernel').read_bytes())==(build/'components/Image').read_bytes()
assert z.unused_data==(build/'lmi.dtb').read_bytes()
ram=gzip.decompress((build/'ram.gz').read_bytes())
assert ram.startswith(b'070701')
assert b'scripts/halium\0' in ram and b'parse-android-dynparts\0' in ram
assert b'scripts/panic/telnet\0' not in ram
offset,span=struct.unpack_from('<QQ',(build/'components/Image').read_bytes(),8)
assert 32768+max(span,(build/'components/Image').stat().st_size)+offset<134217728
assert 134217728+(build/'ram.gz').stat().st_size<150994944
with (out/'userdata.img').open('rb') as f:
    h=f.read(28)
magic,major,minor,fh,ch,block,blocks,chunks,crc=struct.unpack('<IHHHHIIII',h)
assert magic==0xed26ff3a and major==1 and fh==28 and ch==12 and block==4096
assert blocks*block==8*1024**3
print('PASS: Android v2 boot header, non-overlapping load regions, exact kernel/DTB/initrd, Halium userdata layout, 8 GiB sparse userdata')
print('Hardware validation pending: Android HAL, Lomiri display and touch on lmi')
