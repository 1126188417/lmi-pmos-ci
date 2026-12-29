set -euo pipefail
grep -E 'CONFIG_(ANDROID_BINDER|DRM_MSM|DRM_KMS|DMA_HEAP|ION=|SYNC_FILE|ASHMEM)' resolved.config || true
gzip -dc lmi-u4.ext4.gz >lmi-u4.ext4
sha256sum -c ROOT.sha256
u(){ debugfs -R "$1" lmi-u4.ext4 2>/dev/null; }
u 'dump /var/lib/lxc/android/android-rootfs.img a.img'
echo '420a7f180daab8a333dd31ff5151134ef35d35259ce552d878eb3803a33e409e  a.img' | sha256sum -c -
u 'cat /var/lib/lxc/android/config'
for p in /var/lib/lxc/android /usr/lib/lxc /usr/lib/halium /usr/lib/aarch64-linux-gnu/mir1/server-platform /usr/lib/aarch64-linux-gnu/libhybris /system /vendor /android /usr/libexec/lxc /usr/libexec/halium /etc/ld.so.conf.d; do echo "$p"; u "ls $p"; done
u 'cat /usr/lib/systemd/system/lxc-android-config.service'
a(){ debugfs -R "$1" a.img 2>/dev/null; }
for p in / /system /system/etc/init /system/lib64 /system/bin /apex /system/apex; do echo "$p"; a "ls $p" | sed -E 's/[0-9]+ +\([0-9]+\) +//g'; done
a 'cat /system/etc/init/hw/init.rc' | grep -Ei 'halium|mount_all|early-init|import|trigger|lxc' || true
echo U6_DETAIL
for p in /system /vendor /apex /android /linkerconfig; do u "stat $p" | grep -E 'Type:|link dest' || :; done
for f in mount-android-system lxc-android-config-mount-apexes; do u "cat /usr/lib/systemd/system/$f.service"; done
u 'cat /var/lib/lxc/android/mount.sh'
u 'ls /var/lib/lxc/android/pre-start.d'
for p in /init /system/bin/init /system/apex/com.android.runtime.apex /system/bin/linker64 /system/lib64/libc.so /vendor; do echo "$p"; a "stat $p" | grep -E 'Type:|link dest' || :; done
a 'cat /system/etc/init/init.halium.rc'
a 'dump /system/bin/init android-init'
file android-init
strings android-init | grep -Ei 'second_stage|halium|lxc|first_stage' | cut -c1-140 | head -40 || :
echo DETAIL6
u 'cat /usr/libexec/lxc-android-config/mount-apexes.py'
for p in com.android.runtime com.android.i18n; do
 a "dump /system/apex/$p.apex $p.zip"
 python3 - "$p.zip" <<'PY'
import sys,zipfile,struct
with zipfile.ZipFile(sys.argv[1]) as z:
 i=z.getinfo('apex_payload.img')
 with open(sys.argv[1],'rb') as f:
  f.seek(i.header_offset+26)
  o=i.header_offset+30+sum(struct.unpack('<HH',f.read(4)))
 print('PAYLOAD',sys.argv[1],o,i.file_size,i.compress_type,z.read(i)[1080:1082].hex())
PY
done
grep -E "CONFIG_(EROFS|SECURITY_SELINUX|DRM|CGROUP_DEVICE)=" resolved.config || true
a 'cat /system/etc/prop.halium' | head -25 || :
