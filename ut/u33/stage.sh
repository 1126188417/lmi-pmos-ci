#!/bin/bash
set -euo pipefail
cd "$RUNNER_TEMP"
git init -q port
git -C port fetch -q --depth=1 https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools.git 7dd99e0de224931a7af1ffcc8d41f3c4c51f5316
git -C port show FETCH_HEAD:prepare-fake-ota.sh | sed -n '50,110p'
curl -fLsS --retry 2 https://github.com/halium/initramfs-tools-halium/releases/download/dynparts/initrd.img-touch-arm64 -o initrd
echo 'da1073d025e3ffca88b70463841509260e364771ce0733ed76a0b6eaf7eedc8e  initrd' | sha256sum -c -
python3 - <<'PY'
import gzip
data=gzip.open("initrd").read()
off=0
while data[off:off+6] in (b'070701',b'070702'):
    size=int(data[off+54:off+62],16)
    n=int(data[off+94:off+102],16)
    name=data[off+110:off+109+n].decode()
    off=(off+110+n+3)&~3
    if size<200000 and (name=='init' or name.startswith('scripts/')):
        for line in data[off:off+size].decode(errors='replace').splitlines():
            if any(k in line for k in ['ubuntu.img','systempart','/userdata','/dev/mapper','/dev/block/by-name','rootfs.img','data=','/data/']):
                print(name,line[:200])
    off=(off+size+3)&~3
print('unpacked bytes',off)
assert off>1000000
PY
base='https://ci.ubports.com/job/UBportsCommunityPortsJenkinsCI/job/ubports%252Fporting%252Fcommunity-ports%252Fjenkins-ci%252Fgeneric_arm64/job'
curl -fLsS --retry 2 "${base%/job}/api/json?tree=jobs%5Bname%5D" | head -c 2000

url="$base/halium-16.0/lastSuccessfulBuild"
curl -fLsS --retry 2 "$url/artifact/halium_halium_arm64.tar.xz" -o halium.tar.xz
sha256sum halium.tar.xz
tar -tJf halium.tar.xz > inventory
head -30 inventory
grep -E '/(system|android-rootfs)\.img$' inventory >image.path
test "$(wc -l <image.path)" -eq 1
tar -xJOf halium.tar.xz -- "$(cat image.path)" >android-rootfs.img
file android-rootfs.img
sha256sum android-rootfs.img
for prop in /system/build.prop /build.prop; do
  debugfs -R "cat $prop" android-rootfs.img 2>/dev/null | grep -E '^ro\.(system\.)?build\.version\.(sdk|release)=' >>versions || true
done
cat versions
grep -Eq '^ro\.(system\.)?build\.version\.sdk=36$' versions
