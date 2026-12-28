"""Check byte layout only. Do not publish this unconfigured boot image."""
from pathlib import Path
from subprocess import run
from hashlib import sha256
import gzip, json, struct, tarfile, tempfile

def require(ok, name):
    if not ok:
        raise ValueError(name)

def align(n):
    return (n+4095)//4096*4096

def verify(data, parts):
    require(data[:8]==b'ANDROID!' and len(data)<=134217728, 'magic or capacity')
    require(struct.unpack_from('<II',data,36)==(4096,2),'page or version')
    require(struct.unpack_from('<I',data,1644)[0]==1660,'header size')
    pos=4096
    for field,part in zip([8,16,1648],parts):
        size=struct.unpack_from('<I',data,field)[0]
        require(size==len(part) and data[pos:pos+size]==part,'component mismatch')
        pos+=align(size)
    require(len(data)==pos,'tail')

release=Path('release.txt').read_text().strip()
names=Path('modules.list').read_text().splitlines()
require(names and release.startswith('4.19.325'),'release')
with tarfile.open('modules.tar') as mods:
    require(mods.getnames()==names,'inventory')
    for m in mods:
        require(m.isfile(),'module type')
        blob=mods.extractfile(m).read()
        require(blob[:4]==b'\x7fELF' and blob[18:20]==b'\xb7\x00','ARM64')
        require(b'vermagic='+release.encode()+b' ' in blob,'module ABI '+m.name)

kernel=Path('Image').read_bytes()
ram=Path('initrd').read_bytes()
require(kernel[56:60]==b'ARM\x64' and gzip.decompress(ram).startswith(b'07070'),'kernel / ramdisk')
with tempfile.TemporaryDirectory() as tmp:
    root=Path(tmp)
    dtb=root/'merged.dtb'
    image=root/'offline.img'
    sizes={}
    for src in ('kona.dtb','kona-v2.dtb','kona-v2.1.dtb'):
        run(['fdtoverlay','-i',src,'-o',dtb,'lmi-sm8250-overlay.dtbo'],check=True)
        run(['python3','packer/mkbootimg.py','--kernel','Image','--ramdisk','initrd','--dtb',dtb,
             '--pagesize','4096','--header_version','2','--base','0x00000000',
             '--cmdline','console=tty0','--output',image],check=True)
        data=image.read_bytes()
        parts=[kernel,ram,dtb.read_bytes()]
        verify(data,parts)
        sizes[src]=len(data)
        try:
            verify(data[:-4096],parts)
        except ValueError:
            pass
        else:
            raise ValueError('accepted truncated image')
report=dict(kernel=release,modules=len(names),boot_bytes=sizes,kernel_sha256=sha256(kernel).hexdigest(),
            device_image_published=False,dtb_selection_verified=False,root_mount_verified=False,hardware_tested=False)
print(report)
Path('rehearsal.json').write_text(json.dumps(report,indent=2))
