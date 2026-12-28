set -euo pipefail
python3 ut/u35/test.py
grep -E '^(CONFIG_(BLK_DEV_LOOP|BLK_DEV_LOOP_MIN_COUNT|EFI_PARTITION|EXT4_FS|BLK_DEV_DM|DM_LINEAR|SCSI_UFSHCD|BLK_DEV_SD|OVERLAY_FS|DEVTMPFS))=' resolved.config
for f in kona.dtb kona-v2.dtb kona-v2.1.dtb; do
  echo "$f"
  fdtget -tx "$f" / qcom,msm-id
done
fdtget -tx lmi-sm8250-overlay.dtbo / qcom,board-id
python3 - <<'PY'
import gzip,re
b=gzip.open('initrd').read()
o=0
while b[o:o+6] in (b'070701',b'070702'):
    size=int(b[o+54:o+62],16)
    n=int(b[o+94:o+102],16)
    name=b[o+110:o+109+n].decode()
    o=(o+110+n+3)&~3
    if name.endswith(('/losetup','/kpartx','/busybox','/dmsetup','/blkid')):
        print('tool',name)
    if name=='scripts/halium':
        for no,line in enumerate(b[o:o+size].decode().splitlines()):
            if re.search(r'losetup|mkfs|/tmpmnt|userdata|datapart|_data|partscan|e2fsck|fsck |systempart|/dev/loop|resize2fs',line):
                print(no+1,line)
    o=(o+size+3)&~3
PY
# Independent read-only nested GPT exercise, only a runner-created file.
tmp=$(mktemp -d)
truncate -s 64M "$tmp/disk"
sgdisk -n 1:2048:10239 -n 2:12288:122879 "$tmp/disk"
loop=$(sudo losetup --find --show --read-only --partscan "$tmp/disk")
trap 'sudo losetup -d "$loop"' EXIT
sudo udevadm settle
test "$(cat /sys/class/block/${loop##*/}p2/start)" = 12288
test "$(cat /sys/class/block/${loop##*/}p2/size)" = 110592
test "$(sudo blockdev --getro "${loop}p2")" = 1
echo 'Read-only nested GPT fixture passed on runner kernel only'
