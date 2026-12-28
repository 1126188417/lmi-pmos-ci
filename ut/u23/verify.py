"""Independent CI artifact audit. No device output, no device access."""
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import tempfile
import zipfile

def require(ok, message):
    if not ok:
        raise ValueError(message)

def unpack(archive,digest,dest,expected):
    require(hashlib.sha256(archive.read_bytes()).hexdigest()==digest, 'zip sha256')
    with zipfile.ZipFile(archive) as z:
        require(len(z.namelist())==len(expected) and set(z.namelist())==expected,'artifact inventory')
        for info in z.infolist():
            require(info.file_size<256*1024**2,'oversize')
            (dest/info.filename).write_bytes(z.read(info))

def verify(dest):
    sums={}
    for row in (dest/'SHA256SUMS').read_text().splitlines():
        digest,name=row.split()
        require(name not in sums, 'repeated digest')
        sums[name]=digest
    require(set(sums)==KERNEL-{'SHA256SUMS'},'missing file digests')
    for name,sha in sums.items():
        require(hashlib.sha256((dest/name).read_bytes()).hexdigest()==sha, name)
    cfg=(dest/'resolved.config').read_text().splitlines()
    for symbol in 'DEVTMPFS FHANDLE SYSVIPC IPC_NS NET_NS PID_NS USER_NS UTS_NS VT VT_CONSOLE ANDROID_BINDER_IPC MACH_XIAOMI_LMI SECURITY_APPARMOR'.split():
        require('CONFIG_'+symbol+'=y' in cfg, symbol)
    audit=json.loads((dest/'audit.json').read_text())
    require(audit['pins']==json.loads(Path('ut/u1/sources.json').read_text()) and audit['resolved'] and audit['target']=='lmi','source pins')
    with (dest/'Image').open('rb') as f:
        h=f.read(64)
    require(len(h)==64 and h[56:60]==b'ARM\x64','ARM64 magic')
    offset,span=struct.unpack_from('<QQ',h,8)
    require(span>0,'invalid effective size')
    print('Image', (dest/'Image').stat().st_size, 'offset',offset,'span',span)
    print('module count',len((dest/'modules.list').read_text().splitlines()))
    overlay=dest/'lmi-sm8250-overlay.dtbo'
    board=subprocess.check_output(['fdtget','-tu',overlay,'/','qcom,board-id'],text=True).strip()
    require(board=='37 0','board mismatch')
    for name in BASES:
        out=dest/'combined.dtb'
        subprocess.run(['fdtoverlay','-i',dest/name,'-o',out,overlay],check=True)
        subprocess.run(['fdtget','-l',out,'/'],stdout=subprocess.DEVNULL,check=True)
        print('merged',name,out.stat().st_size)
    r=json.loads((dest/'rootfs.json').read_text())
    require(r['channel']=='24.04-2.x/arm64/android9plus/stable' and set(r['checks'])=={'arm64','lomiri','noble'},'rootfs report')
    require(r['archive']['checksum']=='78c2886e373f30d4e71acba7265d14a7e1bea9987628220f32604d2b32e8b4db','rootfs digest')
    print('COMPONENT CHECKS PASS. Vendor, boot layout, Halium userspace and runtime unverified. No device image.')

BASES=['kona.dtb','kona-v2.dtb','kona-v2.1.dtb']
KERNEL=set(BASES)|{'lmi-sm8250-overlay.dtbo','Image','audit.json','modules.list','resolved.config','SHA256SUMS'}
if __name__=='__main__':
    with tempfile.TemporaryDirectory() as tmp:
        dest=Path(tmp)
        for name,files in [('kernel',KERNEL),('rootfs',{'rootfs.json'})]:
            digest=Path(name+'.sha256').read_text().strip()
            unpack(Path(name+'.zip'),digest,dest,files)
        verify(dest)
