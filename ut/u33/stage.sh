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
echo "b272c1e7af943852dcda435a8a5b3f965ee4dc8c968d40456cfb338f886d33b6  halium.tar.xz" | sha256sum -c -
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
echo '420a7f180daab8a333dd31ff5151134ef35d35259ce552d878eb3803a33e409e  android-rootfs.img' | sha256sum -c -
mkdir -p reports tree
python3 -u "$GITHUB_WORKSPACE/ut/u23/rootfs.py" "$PWD/os.tar.xz"
mv rootfs.json versions reports/
# Only extract the pinned archive to an isolated directory. No mounts, chroot or target executables.
sudo tar --numeric-owner --same-permissions --xattrs -xJf os.tar.xz -C tree
root="$PWD/tree/system"
target=var/lib/lxc/android/android-rootfs.img
test "$(realpath "$root/var/lib/lxc/android")" = "$root/var/lib/lxc/android"
test ! -e "$root/$target"
test ! -L "$root/$target"
sudo install -m0644 -o root -g root android-rootfs.img "$root/$target"
sudo du -sh "$root"
truncate -s 4096M stage.ext4
sudo mkfs.ext4 -q -F -b 4096 -m 0 -O ^orphan_file,^metadata_csum_seed -L UT_STAGE -d "$root" stage.ext4
e2fsck -fn stage.ext4
debugfs -R "dump /$target reread.img" stage.ext4
cmp android-rootfs.img reread.img
debugfs -R 'cat /usr/lib/os-release' stage.ext4 | grep -F VERSION_CODENAME=noble
debugfs -R 'dump /usr/bin/bash bash.elf' stage.ext4
readelf -h bash.elf | grep AArch64
debugfs -R 'cat /var/lib/dpkg/status' stage.ext4 | grep -Fx 'Package: lomiri'
sha256sum stage.ext4 initrd android-rootfs.img os.tar.xz | tee reports/SHA256SUMS
dumpe2fs -h stage.ext4 >reports/ext4.txt
echo 'OFFLINE ONLY: generic userspace staging image, no lmi-specific boot or mount plan. No installation.' >reports/STATUS
