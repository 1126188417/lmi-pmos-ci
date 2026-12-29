#!/bin/bash
set -euo pipefail
src="$PWD"
mkdir -p out/{install,recovery,reports}
out="$PWD/out"
mkdir -p "$RUNNER_TEMP/lmi-d1"
cd "$RUNNER_TEMP/lmi-d1"
stage=${1:-all}
fetch_artifact() {
    gh api "repos/$GITHUB_REPOSITORY/actions/artifacts/$1/zip" > "$2"
    printf '%s  %s\n' "$3" "$2" | sha256sum -c -
}
if [[ "$stage" == inputs || "$stage" == all ]]; then
fetch_artifact 18063362591 components.zip bc17e7eb0798c2a35b7f5ea108aa167f7f680da50fafde69019a5b2bbcd9d48e
unzip -q components.zip -d components
(cd components && sha256sum -c SHA256SUMS)
fetch_artifact 18066780537 root.zip 2ee6511aa373c1310bb07871f1de071ee7762a662c9b642f71bde604f566fe91
unzip -q root.zip lmi-u4.ext4.gz ROOT.sha256 PACK.sha256
sha256sum -c PACK.sha256
pigz -dc lmi-u4.ext4.gz > lmi-u4.ext4
sha256sum -c ROOT.sha256
rm root.zip lmi-u4.ext4.gz
mv lmi-u4.ext4 ubuntu.img
truncate -s 6G ubuntu.img
e2fsck -fy ubuntu.img
resize2fs ubuntu.img
# Stage all generic adaptation files, not just its Android image.
base='https://ci.ubports.com/job/UBportsCommunityPortsJenkinsCI/job/ubports%252Fporting%252Fcommunity-ports%252Fjenkins-ci%252Fgeneric_arm64/job'
curl -fLsS --connect-timeout 30 --max-time 300 --retry 1 "$base/halium-16.0/lastSuccessfulBuild/artifact/halium_halium_arm64.tar.xz" -o halium.tar.xz
echo 'b272c1e7af943852dcda435a8a5b3f965ee4dc8c968d40456cfb338f886d33b6  halium.tar.xz' | sha256sum -c -
tar -tJf halium.tar.xz | tee "$out/reports/halium-files.txt" | head -70 || true
mkdir generic
sudo tar --numeric-owner --same-permissions -xJf halium.tar.xz -C generic
test -d generic/system
fi

if [[ "$stage" == root || "$stage" == all ]]; then
mkdir root
sudo mount -o loop ubuntu.img root
trap 'sudo umount "$PWD/root" 2>/dev/null || true' EXIT
root="$PWD/root"
sudo cp -a generic/system/. "$root/"
sudo rm -rf generic
rm halium.tar.xz components.zip
if [ -f "$root/var/lib/lxc/android/system.img" ]; then
    sudo mv "$root/var/lib/lxc/android/system.img" "$root/var/lib/lxc/android/android-rootfs.img"
fi
android="$root/var/lib/lxc/android/android-rootfs.img"
echo "420a7f180daab8a333dd31ff5151134ef35d35259ce552d878eb3803a33e409e  $android" | sha256sum -c -

# Record the actual normal boot configuration before applying device additions.
sudo find "$root/etc/systemd" "$root/usr/lib/systemd/system" "$root/var/lib/lxc/android" -maxdepth 2 -type f \
    \( -name '*android*' -o -name '*lomiri*' -o -name '*lightdm*' -o -name 'config*' \) -print | tee "$out/reports/services.txt"
sudo find "$root/etc" "$root/var/lib/lxc/android" -maxdepth 3 -type f \
    \( -name '*android*.service' -o -name 'config' -o -name '*lightdm*.conf' \) \
    -exec sh -c 'echo "--- $1"; cat "$1"' sh {} \; | tee "$out/reports/service-config.txt"

# The normal initrd mounts vendor before LXC starts Android.
printf '%s\n' '/dev/mapper/vendor /vendor ext4 ro,barrier=1 0 0' > fstab.lmi
sudo debugfs -w -R 'write fstab.lmi /fstab.lmi' "$android"
sudo debugfs -R 'cat /fstab.lmi' "$android" | grep -F '/dev/mapper/vendor'
sudo debugfs -R 'cat /system/build.prop' "$android" > "$out/reports/android-build.prop"
grep -E '^ro\.(system\.)?build.version.(sdk|release)=' "$out/reports/android-build.prop"

sudo cp -a "$src/ut/desktop/overlay/." "$root/"
sudo mkdir -p "$root/usr/libexec"
aarch64-linux-gnu-gcc -Wall -Wextra -Werror -Os -static "$src/ut/desktop/binder.c" -o lmi-binder
sudo install -m755 lmi-binder "$root/usr/libexec/lmi-binder"
sudo chmod 755 "$root" "$root/home" "$root/home/phablet"
printf 'phablet:147147\n' | sudo chroot "$root" /usr/sbin/chpasswd
sudo chroot "$root" /usr/bin/getent passwd phablet
for group in video input render; do
    if sudo chroot "$root" getent group "$group"; then
        sudo chroot "$root" usermod -aG "$group" phablet
        if sudo chroot "$root" getent passwd lightdm; then sudo chroot "$root" usermod -aG "$group" lightdm; fi
    fi
done
sudo chroot "$root" /usr/bin/bash -c 'test -x /sbin/init && test -x /usr/bin/lomiri && test -x /usr/bin/lxc-start'

# Install the modules built with this exact device kernel.
release=$(cat components/release.txt)
sudo mkdir -p "$root/usr/lib/modules/$release/kernel"
sudo tar -xf components/modules.tar -C "$root/usr/lib/modules/$release/kernel"
sudo depmod -b "$root" "$release"

# Leave the distribution's normal boot targets and LXC services in charge.
sudo systemctl --root="$root" set-default graphical.target
sudo systemctl --root="$root" enable lightdm.service
sudo systemctl --root="$root" enable lxc-android-config.service
sudo systemctl --root="$root" enable lmi-device-setup.service
sudo systemd-analyze --root="$root" verify lmi-device-setup.service
sudo mkdir -p "$root/var/log/journal"
sudo touch "$root/.writable_image"
sudo cp "$src/ut/desktop/README.zh-CN.md" "$root/etc/lmi-D1.txt"
sudo chroot "$root" /usr/bin/dpkg-query -W lomiri lxc-android-config lightdm | tee "$out/reports/packages.txt"
sync
sudo umount "$root"
trap - EXIT
e2fsck -fn ubuntu.img
fi

if [[ "$stage" == images || "$stage" == all ]]; then
# Standard Halium legacy layout: ubuntu.img inside a real userdata ext4 filesystem.
mkdir userdata
mv ubuntu.img userdata/
truncate -s 8G userdata.raw
mkfs.ext4 -q -F -b 4096 -m 0 -O ^orphan_file,^metadata_csum_seed -L UT_USERDATA -d userdata userdata.raw
e2fsck -fn userdata.raw
debugfs -R 'stat /ubuntu.img' userdata.raw | tee "$out/reports/userdata-root.txt"
img2simg userdata.raw "$out/install/userdata.img"
simg2img "$out/install/userdata.img" userdata-check.raw
cmp userdata.raw userdata-check.raw
rm userdata-check.raw userdata.raw userdata/ubuntu.img

curl -fLsS --connect-timeout 30 --max-time 180 --retry 1 https://github.com/halium/initramfs-tools-halium/releases/download/dynparts/initrd.img-touch-arm64 -o initrd
echo 'da1073d025e3ffca88b70463841509260e364771ce0733ed76a0b6eaf7eedc8e  initrd' | sha256sum -c -
mkdir ram
(cd ram && gzip -dc ../initrd | sudo cpio -id --quiet)
# Use the standard panic display; omit its unauthenticated telnet server.
sudo rm -f ram/scripts/panic/telnet ram/scripts/panic/ORDER
sudo install -m755 "$src/ut/desktop/panic" ram/scripts/panic/lmi
sudo mkdir -p "ram/lib/modules/$release/kernel"
sudo tar -xf components/modules.tar -C "ram/lib/modules/$release/kernel"
sudo find ram/lib/modules -name '*.ko' -printf '%f\n' | sed 's/\.ko$//' | sudo tee ram/lib/modules/modules.load
sudo depmod -b ram "$release"
(cd ram && sudo find . | LC_ALL=C sort | sudo cpio -o --owner=0:0 -H newc --quiet | gzip -n -9) > ram.gz
fdtoverlay -i components/kona-v2.1.dtb -o lmi.dtb components/lmi-sm8250-overlay.dtbo
gzip -n -9 -c components/Image > Image.gz
cat Image.gz lmi.dtb > kernel
git clone -q --depth 1 --branch android-13.0.0_r1 https://android.googlesource.com/platform/system/tools/mkbootimg packer
python3 packer/mkbootimg.py --kernel kernel --ramdisk ram.gz --dtb lmi.dtb --header_version 2 --pagesize 4096 \
    --base 0 --kernel_offset 0x8000 --ramdisk_offset 0x8000000 --tags_offset 0x100 --dtb_offset 0x9000000 \
    --cmdline 'console=tty0 androidboot.hardware=qcom datapart=/dev/sda34' --output "$out/install/boot.img"
test "$(stat -c%s "$out/install/boot.img")" -lt 134217728
python3 "$src/ut/desktop/verify.py" "$out/install" "$PWD" | tee "$out/reports/image-checks.txt"
cp "$src/ut/desktop/Flash-LMI.ps1" "$out/install/"
cp "$src/ut/desktop/README.zh-CN.md" "$out/install/README.zh-CN.md"
(cd "$out/install" && sha256sum boot.img userdata.img Flash-LMI.ps1 README.zh-CN.md > SHA256SUMS)
fi

if [[ "$stage" == recovery || "$stage" == all ]]; then
# Include a separate, paired B19 recovery package so restoration works offline.
fetch_artifact 17818504724 b19.zip 40334f7ea4512c7f922c45cc2610b1523b0c9d5f5e0d0ede4bf37a0639563efc
unzip -q b19.zip -d b19
(cd b19 && sha256sum -c SHA256SUMS.txt)
cp b19/boot-xiaomi-lmi.img "$out/recovery/boot.img"
pigz -dc b19/rootfs-xiaomi-lmi.img.gz | dd of=b19.payload bs=4M conv=sparse status=none
rm b19.zip b19/rootfs-xiaomi-lmi.img.gz
if python3 -c 'import sys;sys.exit(open("b19.payload","rb").read(4)!=bytes.fromhex("3aff26ed"))'; then
    simg2img b19.payload b19.raw
    rm b19.payload
else
    mv b19.payload b19.raw
fi
img2simg b19.raw "$out/recovery/userdata.img"
simg2img "$out/recovery/userdata.img" recovery-check.raw
cmp b19.raw recovery-check.raw
rm recovery-check.raw b19.raw
cp "$src/ut/desktop/Flash-LMI.ps1" "$out/recovery/Restore-B19.ps1"
cp "$src/ut/desktop/RECOVERY.zh-CN.md" "$out/recovery/README.zh-CN.md"
(cd "$out/recovery" && sha256sum boot.img userdata.img Restore-B19.ps1 README.zh-CN.md > SHA256SUMS)
printf '%s\n' 'D1: standard Halium boot and persistent Noble rootfs. Packaging verified; lmi desktop/touch hardware test pending.' > "$out/reports/STATUS.txt"
fi
du -h "$out"/*/*
