set -euo pipefail
# ARM64 reference VM, unrelated to vendor kernel or phone hardware.
mkdir -p apt/lists/partial kroot vm/modules
echo 'deb [arch=arm64 signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] https://deb.debian.org/debian bookworm main' >apt/deb.list
aptopts=(-o "Dir::Etc::sourcelist=$PWD/apt/deb.list" -o Dir::Etc::sourceparts=- -o "Dir::State::lists=$PWD/apt/lists" -o APT::Architecture=arm64 -o APT::Sandbox::User=root)
apt-get "${aptopts[@]}" update -qq
pkg=$(apt-cache "${aptopts[@]}" depends linux-image-arm64 | awk '/Depends: linux-image-[0-9]/{print $2;exit}')
test -n "$pkg"
apt-get "${aptopts[@]}" download "$pkg"
dpkg-deb -x linux-image-*.deb kroot
version=$(basename kroot/lib/modules/*)
depmod -b kroot "$version"
for m in virtio_mmio virtio_pci virtio_scsi scsi_mod sd_mod loop ext4; do
  modprobe -d "$PWD/kroot" -S "$version" --show-depends "$m" | awk '/^insmod /{print $2}'
done | awk '!s[$0]++' >modulelist
i=0
while read -r f; do
  echo "$i $f"
  case "$f" in
    *.xz) xzcat "$f";;
    *.zst) zstdcat "$f";;
    *) cat "$f";;
  esac >vm/modules/$i
  i=$((i+1))
done <modulelist
aarch64-linux-gnu-gcc -Os -static -s ut/u39/loader.c -o vm/loader
(cd vm && find . | cpio -o -H newc --owner=0:0) >loader.cpio
gzip -dc ram.gz >payload.cpio
cat loader.cpio payload.cpio | gzip -n >test.gz
# Create a 4096-byte sector virtual SCSI disk with a nested GPT, never a real disk.
truncate -s $((114898743296+2*1048576)) mock.raw
outer=$(sudo losetup --find --show --sector-size 4096 mock.raw)
inner=
trap 'if [[ -n $inner ]]; then sudo losetup -d "$inner"; fi; if [[ -n $outer ]]; then sudo losetup -d "$outer"; fi' EXIT
test "$(cat /sys/class/block/${outer##*/}/loop/backing_file)" = "$PWD/mock.raw"
sudo sgdisk --set-alignment=1 -n 34:256:28051706 -c 34:userdata "$outer"
sudo losetup -d "$outer"
outer=
inner=$(sudo losetup -f --show --sector-size 4096 --offset 1048576 --sizelimit 114898743296 mock.raw)
test "$(cat /sys/class/block/${inner##*/}/loop/backing_file)" = "$PWD/mock.raw"
sudo sgdisk --set-alignment=1 -n 1:2048:124927 -n 2:124928:28051445 "$inner"
sudo losetup -d "$inner"
inner=
mkdir -p seed/etc
mkfs.ext4 -q -F -O ^orphan_file,metadata_csum_seed -b 4096 -i 1048576 -d seed -E offset=$((1048576+511705088)),nodiscard,lazy_itable_init=1,lazy_journal_init=1 mock.raw 27926518
run(){
    timeout 135 qemu-system-aarch64 -M virt -cpu max -m 1024 -smp 2 -nographic -no-reboot \
      -kernel kroot/boot/vmlinuz-* -initrd test.gz -append 'console=ttyAMA0 rdinit=/loader panic=2' \
      -device virtio-scsi-pci,id=bus0 -drive if=none,id=d0,file=mock.raw,format=raw,readonly=on \
      -device scsi-hd,drive=d0,bus=bus0.0,logical_block_size=4096,physical_block_size=4096 >"$1" 2>&1 || { tail -45 "$1"; exit 1; }
    tail -24 "$1"
    grep -F "$2" "$1"
}
run valid.log LMI39ES00U1E000K00
grep -F U39_UBUNTU_ARM64 valid.log
grep -F 'F000022C2H1R000' valid.log
# Damage only the mock filesystem checksum. Preserve magic and clean state.
python3 - <<'PYTEST'
with open('mock.raw','r+b') as f:
    pos=1048576+511705088+1024+1020
    f.seek(pos)
    old=f.read(1)[0]
    f.seek(pos)
    f.write(bytes([old^1]))
PYTEST
run checksum.log LMI39ES18U1E
grep -Eq 'LMI39ES18U1E[0-9]{3}K04F' checksum.log
if grep -q LMI39ES18U1E000 checksum.log; then exit 1; fi
printf 'BAD!'  | dd of=mock.raw bs=1 seek=$((1048576+511705088+1024+56)) conv=notrunc status=none
run damaged.log LMI39ES17U0E000K00
if grep -q U39_UBUNTU_ARM64 damaged.log; then exit 1; fi
