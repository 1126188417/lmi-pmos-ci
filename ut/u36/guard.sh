#!/bin/sh
# Linux CI prototype. Caller supplies a newly created read-only loop with GPT scanning.
# No filesystem fallback or repair. No init handoff.
set -eu
fail() { echo "STOP $1"; exit 1; }
disk=$1
base=$2
digest=$3
case "$disk" in /dev/loop[0-9]*) ;; *) fail device;; esac
idx=${disk#/dev/loop}
case "$idx" in *[!0-9]*) fail device;; esac
sys=/sys/class/block/loop$idx
[ "$(cat "$sys/ro")" = 1 ] && [ "$(cat "$sys/loop/offset")" = 0 ] || fail readonly
[ "$(cat "$sys/queue/logical_block_size")" = 4096 ] && [ "$(cat "$sys/size")" = 224411608 ] || fail disk
for entry in 1:16384:983040 2:999424:223412144; do
    num=${entry%%:*}
    p=${sys}p$num
    [ -b "${disk}p$num" ] && [ "$(cat "$p/ro")" = 1 ] || fail partition
    [ "$num:$(cat "$p/start"):$(cat "$p/size")" = "$entry" ] || fail layout
done
cd "$base"
mkdir host lower ram view
mount -t ext4 -o ro,noload,nodev,nosuid,noexec "${disk}p2" host
image=host/ubuntu.img
[ -f "$image" ] && [ ! -L "$image" ] || fail missing
[ "$(stat -c %s "$image")" = 4294967296 ] || fail length
[ "$(sha256sum "$image" | cut -d' ' -f1)" = "$digest" ] || fail digest
inner=$(losetup --find --show --read-only "$image")
echo "$inner" >inner
[ "$(blockdev --getro "$inner")" = 1 ] || fail inner
mount -t ext4 -o ro,noload,nodev,nosuid,noexec "$inner" lower
mount -t tmpfs -o size=64M,nodev,nosuid,noexec tmpfs ram
mkdir ram/upper ram/work
mount -t overlay -o lowerdir=lower,upperdir=ram/upper,workdir=ram/work,nodev,nosuid,noexec overlay view
echo 'READ_ONLY_STAGE_READY'
