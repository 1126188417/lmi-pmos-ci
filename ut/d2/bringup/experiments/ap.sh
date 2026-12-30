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
export LC_ALL=C
(
cat >/run/lmi-http.py <<'PY'
import sys,socket,ssl,concurrent.futures
def check(pair):
 h,f=pair
 try:
  addr=socket.getaddrinfo(h,443,f,socket.SOCK_STREAM)[0][4]
  with socket.socket(f) as s:
   s.settimeout(5);s.connect(addr)
   with ssl.create_default_context().wrap_socket(s,server_hostname=h) as t:
    t.sendall(('HEAD / HTTP/1.1\r\nHost: '+h+'\r\nConnection: close\r\n\r\n').encode())
    result=t.recv(120).split(b'\r\n')[0].decode('ascii','replace')
 except Exception as e:result=str(e)[:160]
 print(h,'IPv4' if f==2 else 'IPv6',result,flush=True)
with concurrent.futures.ThreadPoolExecutor(8) as pool:
 list(pool.map(check,[(h,f) for h in ('open-store.io','www.baidu.com','www.ubuntu.com','api.open-meteo.com') for f in (socket.AF_INET,socket.AF_INET6)]))
PY
chmod 644 /run/lmi-http.py
web(){
 echo ROOT
 timeout -k 2 12 python3 /run/lmi-http.py
 echo PHABLET
 timeout -k 2 12 runuser -u phablet -- python3 /run/lmi-http.py
}
{
echo D2V31
pass=$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n')
[ "${#pass}" -eq 24 ] || exit 1
echo "Temporary key: $pass" >/run/lmi-ap-key
sleep 18
state(){
 nmcli -t -f DEVICE,TYPE,STATE dev|grep wifi
 ip -4 route show default |awk '{print $1,$4,$5}'
 for i in /sys/class/net/wl*;do
  echo "${i##*/} $(cat "$i/operstate")"
  iw dev "${i##*/}" info 2>/dev/null |grep -E 'type |channel '
 done
}
web(){
 timeout 12 runuser -u phablet -- python3 /run/lmi-http.py |grep IPv4
}
for i in $(seq 1 160);do
 sta=$(nmcli -t -f DEVICE,TYPE,STATE dev|awk -F: '$2=="wifi"&&$3=="connected"{print $1;exit}')
 if [ -n "$sta" ] && grep -Eq "^$sta[[:space:]]+00000000[[:space:]]" /proc/net/route;then break;fi
 sleep 1
done
ap=$(nmcli -t -f DEVICE,TYPE,STATE dev|awk -F: '$2=="wifi"&&$3=="disconnected"{print $1;exit}')
echo "UPSTREAM=$sta AP=$ap"
state
command -v iw
command -v dnsmasq
command -v iptables
iw list 2>/dev/null | grep -A22 'valid interface combinations'
web
if [ -n "$sta" ] && [ -n "$ap" ];then
 freq=$(iw dev "$sta" link 2>/dev/null |awk '/freq:/{print $2;exit}')
 if [ -z "$freq" ];then freq=$(nmcli -t -f IN-USE,FREQ dev wifi list ifname "$sta" --rescan no|awk -F: '$1=="*"{print $2;exit}');fi
 echo FREQ "$freq"
 band=bg
 chan=6
 if [ "$freq" -ge 2412 ] && [ "$freq" -le 2472 ];then chan=$(((freq-2407)/5));fi
 if [ "$freq" -gt 5000 ] && [ "$freq" -lt 5900 ];then band=a;chan=$(((freq-5000)/5));fi
 nmcli con add save no type wifi ifname "$ap" con-name LMI-Lab30 autoconnect no ssid LMI-Lab30 802-11-wireless.mode ap 802-11-wireless.band "$band" 802-11-wireless.channel "$chan" 802-11-wireless.cloned-mac-address 02:4C:4D:49:30:01 wifi-sec.key-mgmt wpa-psk wifi-sec.psk "$pass" wifi-sec.proto rsn ipv4.method shared ipv4.never-default yes ipv6.method disabled
 timeout 38 nmcli -w 32 con up id LMI-Lab30 ifname "$ap"
 sleep 5
 echo AFTER
 state
 cat "/sys/class/net/$ap/address"
 ip -4 addr show dev "$ap"|grep inet
 cat /proc/sys/net/ipv4/ip_forward
 iptables -t nat -S | grep -i MASQUERADE |head -4
 pgrep -c dnsmasq
 web
 journalctl -b -u NetworkManager -o cat --no-pager | grep -Ei 'LMI-Lab30|dnsmasq.*fail|hotspot|no suitable|failed to start.*ap|failed to set.*mac' |grep -vi 'psk' |tail -15
fi
echo END
} >/run/d2.txt 2>&1
touch /run/lmi.done
) &
for n in $(seq 1 260); do [ ! -e /run/lmi.done ] || break; sleep 1; done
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
