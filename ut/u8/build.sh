set -euo pipefail
grep -Fx CONFIG_ANDROID_BINDERFS=y resolved.config
grep -Fx CONFIG_ANDROID_BINDER_IPC=y resolved.config
gcc -Wall -Wextra -Werror -Os ut/u8/lptest.c -lcrypto -o test-lp
python3 ut/u8/lptest.py
echo "0634848589e9e459d7724b110f2a60913a425ad23aad90d819c5cd0921e2ecb6  Image" | sha256sum -c -
grep -Fq "+LSM_HOOK(int, -ENOPARAM, fs_context_parse_param," u39e-param.patch
grep -Fx CONFIG_BPF_LSM=y resolved.config
grep -Fx CONFIG_SECURITY_APPARMOR=y resolved.config
for sym in DEVTMPFS EXT4_FS BLK_DEV_LOOP EFI_PARTITION USB_CONFIGFS USB_CONFIGFS_NCM RD_GZIP; do grep -Fx "CONFIG_$sym=y" resolved.config; done
mkdir -p apt/lists/partial kroot vm/modules
echo 'deb [arch=arm64 signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] https://deb.debian.org/debian bookworm main' >apt/deb.list
aptopts=(-o "Dir::Etc::sourcelist=$PWD/apt/deb.list" -o Dir::Etc::sourceparts=- -o "Dir::State::lists=$PWD/apt/lists" -o APT::Architecture=arm64 -o APT::Sandbox::User=root)
apt-get "${aptopts[@]}" update -qq
apt-get "${aptopts[@]}" download libssl-dev libdrm-dev
dpkg-deb -x libssl-dev*.deb ssl
dpkg-deb -x libdrm-dev*.deb ssl
sha256sum -c PACK.sha256
gzip -dc lmi-u4.ext4.gz >lmi-u4.ext4
sha256sum -c ROOT.sha256
test "$(stat -c%s lmi-u4.ext4)" = 4294967296
rm lmi-u4.ext4.gz
printf '#define ROOT_HASH "%s"\n' "$(cut -d' ' -f1 ROOT.sha256)" >ut/u8/pin.h
cat ut/u8/pin.h
aarch64-linux-gnu-gcc -Wall -Wextra -Werror -static -Os -s -Issl/usr/include -Issl/usr/include/libdrm -Issl/usr/include/aarch64-linux-gnu ut/u8/init.c ssl/usr/lib/aarch64-linux-gnu/libcrypto.a ssl/usr/lib/aarch64-linux-gnu/libdrm.a -o init
mkdir -p ram/{host,dev,sys} out
cp init ram/
cp ut/u8/session ram/
sudo mknod -m600 ram/dev/console c 5 1
(cd ram && find . | LC_ALL=C sort | cpio -o --owner=0:0 -H newc | gzip -n -9) >ram.gz
fdtoverlay -i kona-v2.1.dtb -o lmi.dtb lmi-sm8250-overlay.dtbo
fdtget -tx kona-v2.1.dtb / qcom,msm-id | grep -x '164 20001'
fdtget -tx lmi-sm8250-overlay.dtbo / qcom,board-id | grep -x '25 0'
gzip -n -9 -c Image >Image.gz
cat Image.gz lmi.dtb >kernel
python3 packer/mkbootimg.py --kernel kernel --ramdisk ram.gz --dtb lmi.dtb --header_version 2 --pagesize 4096 --base 0 --kernel_offset 0x8000 --ramdisk_offset 0x8000000 --tags_offset 0x100 --dtb_offset 0x9000000 --cmdline 'console=tty0 panic=12 androidboot.hardware=qcom' --output out/lmi-u8-trial.img
python3 - <<'PY'
from pathlib import Path
import struct,zlib,gzip
b=Path('out/lmi-u8-trial.img').read_bytes()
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
source ut/u8/vm.sh
hash=$(sha256sum out/lmi-u8-trial.img | cut -d' ' -f1)
sed "s/@HASH@/$hash/" ut/u8/Start-LMI.txt >out/Start-LMI.txt
pwsh -NoProfile -Command '[void][scriptblock]::Create((Get-Content -Raw out/Start-LMI.txt))'
sha256sum out/Start-LMI.txt
