#!/bin/bash
# CI only: destructive setup is restricted to a fresh sparse fixture on the runner.
set -euo pipefail
[[ "$GITHUB_ACTIONS" == true && $EUID == 0 ]]
guard="$PWD/ut/u36/guard.sh"
tmp=$(mktemp -d)
cd "$tmp"
mkdir seed
cleanup() {
    set +e
    for d in view ram lower host seed; do
        if mountpoint -q "$d"; then umount "$d"; fi
    done
    if test -f inner; then losetup -d "$(cat inner)"; fi
    if [[ -n ${loop:-} ]]; then losetup -d "$loop"; fi
}
trap cleanup EXIT
truncate -s 114898743296 fixture
loop=$(losetup -f --show --sector-size 4096 --partscan fixture)
[[ "$(cat /sys/class/block/${loop##*/}/loop/backing_file)" == "$tmp/fixture" ]]
sgdisk --set-alignment=1 -n 1:2048:124927 -n 2:124928:28051445 "$loop"
partprobe "$loop"
udevadm settle
[[ "$(cat /sys/class/block/${loop##*/}p2/start)" = 999424 ]]
mkfs.ext4 -q -m 0 -i 1048576 -b 4096 -E lazy_itable_init=1,lazy_journal_init=1 "${loop}p2"
reject() {
    local reason=$1
    shift
    local d
    d=$(mktemp -d)
    if sh "$guard" "$loop" "$d" "$@" >guard.log; then exit 1; fi
    cat guard.log
    grep -Fx "STOP $reason" guard.log
    if mountpoint -q "$d/host"; then umount "$d/host"; fi
}
reject readonly unused
mount "${loop}p2" seed
printf 'B19 fixture' >seed/sentinel
truncate -s 4096M seed/ubuntu.img
umount seed
losetup -d "$loop"
loop=
ro() {
    loop=$(losetup -f --show --read-only --sector-size 4096 --partscan fixture)
    udevadm settle
}
ro
reject digest invalid
losetup -d "$loop"
loop=$(losetup -f --show --sector-size 4096 --partscan fixture)
udevadm settle
mount "${loop}p2" seed
mv seed/ubuntu.img seed/other
umount seed
losetup -d "$loop"
ro
reject missing unused
losetup -d "$loop"
loop=$(losetup -f --show --sector-size 4096 --partscan fixture)
udevadm settle
mount "${loop}p2" seed
cp --sparse=always "$1" seed/ubuntu.img
umount seed
losetup -d "$loop"
loop=
sha=$(sha256sum "$1" | cut -d' ' -f1)
ro
sh "$guard" "$loop" "$tmp" "$sha"
grep -Fx VERSION_CODENAME=noble view/usr/lib/os-release
cmp "$2" view/var/lib/lxc/android/android-rootfs.img
test "$(cat host/sentinel)" = "B19 fixture"
touch view/U36-write-test
test -f ram/upper/U36-write-test
test ! -e lower/U36-write-test
findmnt -n -o FSTYPE,OPTIONS -T host
findmnt -n -o FSTYPE,OPTIONS -T lower
findmnt -n -o FSTYPE,OPTIONS -T view
echo 'PASS runner-only nested 4K GPT, read-only host, read-only UT, tmpfs overlay; no init executed'
