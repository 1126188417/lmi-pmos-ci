"""Check known B19 Android v2 header, not a device backup."""
from pathlib import Path
from zipfile import ZipFile
import hashlib,struct,json

def check(ok):
    if not ok:
        raise ValueError('B19 reference mismatch')

with ZipFile('b19.zip') as z:
    info=z.getinfo('boot-xiaomi-lmi.img')
    check(info.file_size<=134217728)
    data=z.read(info)
check(hashlib.sha256(data).hexdigest()=='dbcfab338b67008d95b8475cc3d6e65682b3a4a4b689c005e4507badde3fd990')
check(data[:8]==b'ANDROID!')
ks,ka,rs,ra,ss,sa,ta,page,v=struct.unpack_from('<9I',data,8)
check(page==4096 and v==2)
rec,rec_off,hs,ds,da=struct.unpack_from('<IQIIQ',data,1632)
check(hs==1660)
def align(n):
    return (n+page-1)//page*page
end=page+sum(map(align,[ks,rs,ss,rec,ds]))
check(end<=len(data))
cmd=(data[64:576]+data[608:1632]).split(b'\0')[0].decode('ascii')
start=page+align(ks)
print(json.dumps(dict(kernel_bytes=ks,ramdisk_bytes=rs,second_bytes=ss,dtb_bytes=ds,
  recovery_dtbo_bytes=rec,tail=len(data)-end,cmdline=cmd,
  kernel_addr=hex(ka),ramdisk_addr=hex(ra),tags=hex(ta),second_addr=hex(sa),
  dtb_addr=hex(da),ramdisk_magic=data[start:start+4].hex(),kernel_magic=data[page:page+4].hex(),
  kernel_has_fdt=data[page:page+ks].rfind(bytes.fromhex('d00dfeed'))>=0)))
