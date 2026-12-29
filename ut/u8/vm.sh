set -euo pipefail
# ARM64 reference VM, unrelated to vendor kernel or phone hardware.
pkg=$(apt-cache "${aptopts[@]}" depends linux-image-arm64 | awk '/Depends: linux-image-[0-9]/{print $2;exit}')
test -n "$pkg"
apt-get "${aptopts[@]}" download "$pkg"
dpkg-deb -x linux-image-*.deb kroot
version=$(basename kroot/lib/modules/*)
depmod -b kroot "$version"
grep 'ANDROID_BINDER' kroot/boot/config-* || true
binder_mod=()
if modinfo -b kroot -k "$version" binder_linux >/dev/null 2>&1; then binder_mod=(binder_linux); fi
for m in virtio_mmio virtio_pci virtio_scsi scsi_mod sd_mod loop ext4 overlay virtio_gpu "${binder_mod[@]}"; do
  modprobe -d "$PWD/kroot" -S "$version" --show-depends "$m" | awk '/^insmod /{print $2}'
done | awk '!s[$0]++' >modulelist
i=0
while read -r f; do
  echo "$i $f"
  if [[ "$f" = *binder_linux.ko* ]]; then echo "$i" >vm/binder-index; fi
  case "$f" in
    *.xz) xzcat "$f";;
    *.zst) zstdcat "$f";;
    *) cat "$f";;
  esac >vm/modules/$i
  i=$((i+1))
done <modulelist
aarch64-linux-gnu-gcc -Os -static -s ut/u8/loader.c -o vm/loader
(cd vm && find . | cpio -o -H newc --owner=0:0) >loader.cpio
gzip -dc ram.gz >payload.cpio
cat loader.cpio payload.cpio | gzip -n >test.gz
# Create a 4096-byte sector virtual SCSI disk with a nested GPT, never a real disk.
truncate -s $((114898743296+9126805504+3*1048576)) mock.raw
outer=$(sudo losetup --find --show --sector-size 4096 mock.raw)
inner=
trap 'if [[ -n $inner ]]; then sudo losetup -d "$inner"; fi; if [[ -n $outer ]]; then sudo losetup -d "$outer"; fi' EXIT
test "$(cat /sys/class/block/${outer##*/}/loop/backing_file)" = "$PWD/mock.raw"
sudo sgdisk --set-alignment=1 -n 34:256:28051706 -c 34:userdata -n 33:28051968:+2228224 -c 33:super "$outer"
sudo losetup -d "$outer"
outer=
inner=$(sudo losetup -f --show --sector-size 4096 --offset 1048576 --sizelimit 114898743296 mock.raw)
test "$(cat /sys/class/block/${inner##*/}/loop/backing_file)" = "$PWD/mock.raw"
sudo sgdisk --set-alignment=1 -n 1:2048:124927 -n 2:124928:28051445 "$inner"
sudo losetup -d "$inner"
inner=
# Give Android a test vendor with identity properties only. No HALs or private blobs.
dd if=test-lp.bin of=mock.raw bs=4096 seek=28051968 conv=notrunc status=none
mkdir mock-vendor
printf '%s\n' ro.product.vendor.device=lmi ro.vendor.build.version.sdk=36 >mock-vendor/build.prop
mkfs.ext4 -q -F -O ^orphan_file -b 4096 -d mock-vendor -E offset=$((28051968*4096+1048576)),nodiscard mock.raw 351992
mkdir -p seed/etc seed/home/user
mv lmi-u4.ext4 seed/home/user/
mkfs.ext4 -q -F -O ^orphan_file,metadata_csum_seed -b 4096 -i 1048576 -d seed -E offset=$((1048576+511705088)),nodiscard,lazy_itable_init=1,lazy_journal_init=1 mock.raw 27926518
run(){
    timeout 610 qemu-system-aarch64 -M virt -cpu max -m 1536 -smp 2 -serial stdio -monitor none -no-reboot \
      -kernel kroot/boot/vmlinuz-* -initrd test.gz -append 'console=ttyAMA0 rdinit=/loader panic=2' \
      -device virtio-gpu-pci -display none -device virtio-scsi-pci,id=bus0 -drive if=none,id=d0,file=mock.raw,format=raw,readonly=on \
      -device scsi-hd,drive=d0,bus=bus0.0,logical_block_size=4096,physical_block_size=4096 >"$1" 2>&1 || { tail -65 "$1"; exit 1; }
    grep -E 'U8_|LMIT8|HAL_HINT' "$1" || true
    tail -65 "$1"
    grep -F "$2" "$1"
}
run valid.log U8_DBUS_OK
grep -Ei 'binder|finit_module|U8_IPC' valid.log | tail -15
grep -F U8_TRY_LOMIRI valid.log
grep -F U8_SESSION_OK valid.log
grep -F "U8_ANDROID=6 VENDOR=5" valid.log
grep -F U8_BINDER= valid.log
grep -F "U8_BINDER=7 errno=0" valid.log
grep -F "mirserver: Starting" valid.log
if grep -Eq "U8_LOMIRI_EXIT 12[67]|error while loading shared libraries|failed to exec" valid.log; then exit 1; fi
grep -E "LMIT8S6[23]V1O1U1" valid.log
grep -F U4_NOBLE_EXEC_OK valid.log
grep -F 'systemd 255' valid.log || grep -E 'systemd [0-9]+' valid.log
# Unlink the image in the mock filesystem to exercise missing input.
offset=$((1048576+511705088))
mockloop=$(sudo losetup --find --show --offset "$offset" --sizelimit 114387017728 mock.raw)
test "$(cat /sys/class/block/${mockloop##*/}/loop/backing_file)" = "$PWD/mock.raw"
sudo debugfs -w -R 'unlink /home/user/lmi-u4.ext4' "$mockloop"
sudo losetup -d "$mockloop"
run missing.log LMIT8S32V0O0U0E000K00
if grep -q U4_NOBLE_EXEC_OK missing.log; then exit 1; fi
# Damage only the mock filesystem checksum. Preserve magic and clean state.
python3 - <<'PYTEST'
with open('mock.raw','r+b') as f:
    pos=1048576+511705088+1024+1020
    f.seek(pos)
    old=f.read(1)[0]
    f.seek(pos)
    f.write(bytes([old^1]))
PYTEST
run checksum.log LMIT8S18V0O0U0E
grep -Eq 'LMIT8S18V0O0U0E[0-9]{3}K04' checksum.log
if grep -q LMIT8S18V0O0U0E000 checksum.log; then exit 1; fi
printf 'BAD!'  | dd of=mock.raw bs=1 seek=$((1048576+511705088+1024+56)) conv=notrunc status=none
run damaged.log LMIT8S17V0O0U0E000K00
if grep -q U4_NOBLE_EXEC_OK damaged.log; then exit 1; fi
