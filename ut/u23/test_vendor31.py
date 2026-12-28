from pathlib import Path
from hashlib import sha256
from struct import pack
import tempfile
import subprocess
import sys
from vendor31 import locate,read_properties

def digest(b):
    return sha256(b).digest()

def fixture():
    g=pack('<II32sIII',0x616c4467,52,bytes(32),65536,2,4096)
    t=pack('<36sIIIIQIQI',b'vendor',0,0,1,0,1441759232//512,0,2048,0)
    t+=pack('<QIIQ36sI',2048,0,0,9126805504,b'super',0)
    h=pack('<IHHI32sI32s12I',0x414c5030,10,0,128,bytes(32),len(t),digest(t),
           0,1,52,52,1,24,76,0,48,76,1,64)
    return bytes(4096)+g[:8]+digest(g)+g[40:]+bytes(8192-52)+h[:12]+digest(h)+h[44:]+t

for bad in (0,4096,4108,12288,12324,12418):
    b=bytearray(fixture())
    b[bad]^=1
    try:
        value=locate(lambda o,n:bytes(b[o:o+n]),9126805504)
    except ValueError:
        assert bad
    else:
        assert not bad and value==(1048576,1441759232)
print('LP tests passed')
if '--ext4' in sys.argv:
    with tempfile.TemporaryDirectory() as d:
        root=Path(d)/'vendor'
        (root/'etc').mkdir(parents=True)
        for rel in ('build.prop','etc/build.prop'):
            prop=root/rel
            prop.write_text('ro.vendor.build.version.sdk=33\nro.product.vendor.device=lmi\nro.vendor.build.fingerprint=brand/example/lmi:13/secret\nro.serialno=secret\n')
            img=Path(d)/'vendor.ext4'
            subprocess.run(['mkfs.ext4','-q','-F','-b','4096','-d',root,img,'32M'],check=True)
            with img.open('rb') as f:
                def read(o,n):
                    f.seek(o)
                    return f.read(n)
                assert read_properties(read,img.stat().st_size)==dict(sdk='33',device='lmi',fingerprint_lmi=True,has_build_prop=True)
            prop.unlink()
    print('ext4 + property filtering passed')
