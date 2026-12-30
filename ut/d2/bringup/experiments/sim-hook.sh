mkdir -p /run/systemd/system/ofono.service.d
cat >/run/systemd/system/ofono.service.d/zz-lmi.conf <<'UNIT'
[Service]
Environment=OFONO_SYSTEM_APNDB_PATH=/usr/share/lineageos-apndb/apns-conf.xml
ExecStart=
ExecStart=/usr/sbin/ofonod -P stktest,sap,udev,dun,smart,hfp,hfp_bluez5,provision,ril --nodetach
UNIT
mkdir -p /run/lmi-ofono
cp -a "${rootmnt}/etc/ofono/." /run/lmi-ofono/
cat >/run/lmi-ofono/binder.conf <<'BINDER'
[Settings]
[slot1]
Slot=0
[slot2]
Slot=1
BINDER
mount --bind /run/lmi-ofono "${rootmnt}/etc/ofono"
