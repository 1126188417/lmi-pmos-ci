set -euo pipefail
echo "0634848589e9e459d7724b110f2a60913a425ad23aad90d819c5cd0921e2ecb6  Image" | sha256sum -c -
grep -Fq "+LSM_HOOK(int, -ENOPARAM, fs_context_parse_param," u39e-param.patch
grep -Fx CONFIG_BPF_LSM=y resolved.config
grep -Fx CONFIG_SECURITY_APPARMOR=y resolved.config
for sym in DEVTMPFS EXT4_FS BLK_DEV_LOOP EFI_PARTITION USB_CONFIGFS USB_CONFIGFS_NCM RD_GZIP; do grep -Fx "CONFIG_$sym=y" resolved.config; done
gcc -Wall -Wextra -Werror -static -Os ut/u39/init.c -o native
aarch64-linux-gnu-gcc -Wall -Wextra -Werror -static -Os -s ut/u39/init.c -o init
mkdir -p ram/{host,dev,sys,ubuntu/usr/bin,ubuntu/lib/aarch64-linux-gnu} out
cp init ram/
python3 ut/u23/rootfs.py os.tar.xz
python3 - <<'PY'
import tarfile,pathlib
needed={'usr/bin/bash','usr/lib/aarch64-linux-gnu/libc.so.6','usr/lib/aarch64-linux-gnu/libtinfo.so.6.4','usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1'}
with tarfile.open('os.tar.xz','r|xz') as t:
    for m in t:
        p=pathlib.Path(m.name).as_posix().removeprefix('system/')
        if 'libtinfo.so.' in p and m.isfile() and p.startswith('usr/lib/aarch64-linux-gnu/'):
            p='usr/lib/aarch64-linux-gnu/libtinfo.so.6.4'
        if p not in needed or not m.isfile(): continue
        name=pathlib.Path(p).name
        target={'bash':'usr/bin/bash','ld-linux-aarch64.so.1':'lib/ld-linux-aarch64.so.1','libtinfo.so.6.4':'lib/aarch64-linux-gnu/libtinfo.so.6'}.get(name,'lib/aarch64-linux-gnu/'+name)
        dst=pathlib.Path('ram/ubuntu')/target
        dst.write_bytes(t.extractfile(m).read())
        dst.chmod(0o755)
        needed.remove(p)
assert not needed,needed
PY
qemu-aarch64 -L ram/ubuntu ram/ubuntu/usr/bin/bash --noprofile --norc -c 'echo "Ubuntu shell $BASH_VERSION"'
mkdir control-tree
echo LMI39E >control-tree/marker
truncate -s 16M ram/control.img
mkfs.ext4 -q -F -b 4096 -O ^orphan_file,metadata_csum_seed -d control-tree ram/control.img
e2fsck -fn ram/control.img
grep -E '^CONFIG_(CRYPTO_CRC32C|CRYPTO_CRC32C_ARM64|CRC32|PROC_FS|EXT4_FS|CRYPTO_MANAGER)=' resolved.config
sudo mknod -m600 ram/dev/console c 5 1
(cd ram && find . | LC_ALL=C sort | cpio -o --owner=0:0 -H newc | gzip -n -9) >ram.gz
fdtoverlay -i kona-v2.1.dtb -o lmi.dtb lmi-sm8250-overlay.dtbo
fdtget -tx kona-v2.1.dtb / qcom,msm-id | grep -x '164 20001'
fdtget -tx lmi-sm8250-overlay.dtbo / qcom,board-id | grep -x '25 0'
gzip -n -9 -c Image >Image.gz
cat Image.gz lmi.dtb >kernel
python3 packer/mkbootimg.py --kernel kernel --ramdisk ram.gz --dtb lmi.dtb --header_version 2 --pagesize 4096 --base 0 --kernel_offset 0x8000 --ramdisk_offset 0x8000000 --tags_offset 0x100 --dtb_offset 0x9000000 --cmdline 'console=tty0 panic=12 androidboot.hardware=qcom' --output out/lmi-u39e-ram-probe.img
python3 - <<'PY'
from pathlib import Path
import struct,zlib,gzip
b=Path('out/lmi-u39e-ram-probe.img').read_bytes()
assert len(b)<134217728 and b[:8]==b'ANDROID!'
assert struct.unpack_from('<II',b,36)==(4096,2)
assert [struct.unpack_from('<I',b,i)[0] for i in [12,20,32,1652]]==[32768,134217728,256,150994944]
o=4096
for pos,file in [(8,'kernel'),(16,'ram.gz'),(1648,'lmi.dtb')]:
    s=struct.unpack_from('<I',b,pos)[0]
    assert b[o:o+s]==Path(file).read_bytes()
    print(file,s)
    o+=(s+4095)//4096*4096
assert o==len(b)
image=Path('Image').read_bytes()
offset,span=struct.unpack_from('<QQ',image,8)
assert image[56:60]==b'ARM\x64' and span>0
assert 32768+max(len(image),span,Path('kernel').stat().st_size)+offset<134217728
assert 134217728+Path('ram.gz').stat().st_size<150994944
assert 150994944+Path('lmi.dtb').stat().st_size<167772160
print("layout check",len(b),len(image),offset,span)

z=zlib.decompressobj(31)
assert z.decompress(Path('kernel').read_bytes())==Path('Image').read_bytes()
assert z.unused_data==Path('lmi.dtb').read_bytes()
assert gzip.decompress(Path('ram.gz').read_bytes()).startswith(b'070701')
PY
(cd out && sha256sum *.img | tee SHA256SUMS)
hash=$(sha256sum out/lmi-u39e-ram-probe.img | cut -d' ' -f1)
sed "s/@HASH@/$hash/" ut/u39/Test-U39.ps1 >out/Test-U39.ps1
pwsh -NoProfile -Command '[void][scriptblock]::Create((Get-Content -Raw out/Test-U39.ps1))'
