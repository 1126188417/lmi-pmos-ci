cp /lmi.disk /run/lmi.disk
cat >/run/systemd/system/lmi-d2.service <<'UNIT'
[Unit]
Description=LMI D2 display test
DefaultDependencies=no
After=local-fs.target
Before=shutdown.target
Conflicts=shutdown.target
[Service]
ExecStart=/bin/sh /run/lmi.sh
UNIT
ln -s ../lmi-d2.service /run/systemd/system/basic.target.wants/lmi-d2.service
cat >/run/lmi.sh <<'SCRIPT'
umask 077
sleep 36
{
echo D2V29
export LC_ALL=C
systemctl show ofono -p DropInPaths; ps -o args= -C ofonod
grep -Ev '^([#;]|$)' /etc/ofono/ril_subscription.conf
ls -l /usr/lib/*/ofono/plugins/*binder* /etc/ofono* /dev/*binder
cat /usr/libexec/lxc-android-config/ofonod-wrapper
timeout 4 lxc-attach -n android -- /system/bin/logcat -d -b all |grep -Ei 'rmt_storage|rmtfs|modemst|qcrild.*(error|fail)|rild.*(exit|status)'|grep -viE 'imei|imsi|iccid|serial|[0-9]{10}'|tail -24
check(){
nmcli radio
timeout 4 busctl call org.ofono / org.ofono.Manager GetModems |grep -oE '/(ril|slot|binder)[_0-9]+|org.ofono.[a-zA-Z]+' |sort -u
timeout 6 python3 - <<'PYSIM'
import dbus
b=dbus.SystemBus()
def iface(p,i):
 return dbus.Interface(b.get_object('org.ofono',p),'org.ofono.'+i)
for p,m in iface('/','Manager').GetModems():
 print(p,'Powered',bool(m.get('Powered')),'Online',bool(m.get('Online')),list(map(str,m.get('Interfaces',[]))))
 for name,keys in [('SimManager',['Present','PinRequired']),('NetworkRegistration',['Status','Technology','Strength']),('ConnectionManager',['Attached','Powered','RoamingAllowed'])]:
  try:
   f=iface(p,name)
   props=f.GetProperties()
   print(name,[(k,str(props.get(k))) for k in keys])
   if name=='ConnectionManager':
    for path,c in f.GetContexts(): print(path,c.get('Type'),bool(c.get('Active')),bool(c.get('AccessPointName')),list(c.get('Settings',{}).keys()))
  except dbus.DBusException as e: print(e.get_dbus_name())
PYSIM
}
check
systemctl is-active ofono
find /usr/lib -iname '*ofono*binder*' -o -iname '*binder*.so' |head -24
ls /usr/share/ofono /usr/share/gbinder* /etc/ofono
ls -la /etc/ofono
cat /etc/ofono/binder.conf
grep -E 'binderplugin|libgbinder' /proc/$(pidof ofonod)/maps |awk '{print $NF}'|sort -u
command -v gbinder-list
command -v gbinder
strings /usr/lib/aarch64-linux-gnu/ofono-sailfish/plugins/binderplugin.so |grep -Ei 'binder.conf|/etc/|slot[12]|/dev/hw|RadioInterface|ConfigInterface|RadioVersion|/dev/binder|/ril_' |head -28
ls -l /dev/binderfs
timeout 4 lxc-attach -n android -- /system/bin/lshal 2>/dev/null |grep 'IRadio/slot' |head -12
sleep 12
check
journalctl -b -u ofono --no-pager -o cat |grep -viE 'imsi|iccid|imei|subscriber|msisdn|password|serial|[0-9]{10}' | tail -65
dmesg | grep -Ei 'remoteproc.*modem|modem.*(error|crash|failed)|qmi.*(failed|error)|pil.*modem|rmnet.*fail' |tail -20
echo END
} >/run/d2.txt 2>&1
head -c 1048576 /run/d2.txt | dd of=/run/lmi.disk bs=512 seek=97 conv=notrunc
cd /sys/kernel/config/usb_gadget || exit 1
for g in */UDC; do [ -f "$g" ] && echo '' >"$g"; done
mkdir d2 && cd d2 || exit 1
echo 0x1d6b >idVendor
echo 0x0105 >idProduct
mkdir strings/0x409 configs/c.1 functions/mass_storage.0
echo LMIUTD2LOGS >strings/0x409/serialnumber
echo Linux >strings/0x409/manufacturer
echo D2 >strings/0x409/product
echo 1 >functions/mass_storage.0/lun.0/ro
echo /run/lmi.disk >functions/mass_storage.0/lun.0/file
ln -s "$PWD/functions/mass_storage.0" configs/c.1/mass_storage.0
for u in /sys/class/udc/*; do echo "${u##*/}" >UDC && break; done
exit 0
SCRIPT
