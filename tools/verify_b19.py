"""Inspect the exported Android-sparse or raw pmOS image. Never mount partitions."""
from pathlib import Path
import os
import re
import struct
import subprocess
import sys
import tempfile

def offset(img):
    indexes = set()
    with img.open("rb") as f:
        hdr = f.read(32768)
        for size in [512, 4096]:
            lba = struct.unpack_from("<I", hdr, 446 + 16 + 8)[0]
            indexes.add(lba * size)
            if hdr[size:size+8] == b"EFI PART":
                table, count, length = struct.unpack_from("<QII", hdr, size+72)
                if count >= 2 and 128 <= length <= 4096:
                    f.seek(table*size + length + 32)
                    raw = f.read(8)
                    if len(raw)==8:
                        indexes.add(struct.unpack("<Q", raw)[0] * size)
        roots = []
        for start in indexes:
            if 0 < start < img.stat().st_size:
                f.seek(start+1024)
                sb = f.read(1024)
                if sb[56:58] == b"\x53\xef" and sb[120:136].rstrip(b"\0")==b"pmOS_root":
                    roots.append(start)
        if len(roots) != 1:
            raise SystemExit(f"expected exactly one pmOS_root, offsets={indexes}")
        return roots[0]

def audit(img):
    def debug(cmd):
        return subprocess.run(["debugfs","-R",cmd,str(img)], check=True,
                              stdout=subprocess.PIPE,stderr=subprocess.PIPE).stdout
    def read(name):
        return debug("cat "+name)
    def exists(path):
        return b"Inode:" in debug("stat "+path)
    def require(ok, name):
        if not ok:
            raise SystemExit("FAIL: "+name)
        print("PASS:",name,flush=True)
    for f in ("/usr/bin/lmi-connect","/usr/share/applications/lmi-connect.desktop",
              "/etc/ssh/sshd_config.d/00-lmi-usb.conf","/etc/nftables.d/60_lmi.nft",
              "/usr/share/glib-2.0/schemas/95_lmi.gschema.override"):
        require(read(f)==(Path("packages/device-xiaomi-lmi")/("lmi-connect.py" if f.endswith("/lmi-connect") else Path(f).name)).read_bytes(),f)
    require(re.search(rb"Mode:\s+0*755\b",debug("stat /usr/bin/lmi-connect")), "helper executable")
    for path in ("/usr/bin/squeekboard", "/usr/bin/nmcli", "/usr/bin/usb-signaller",
                 "/usr/lib/usb-signaller/usb-signaller.toml", "/usr/bin/python3",
                 "/usr/lib/girepository-1.0/Gtk-3.0.typelib"):
        require(exists(path),path)
    desktop = read("/usr/share/applications/sm.puri.OSK0.desktop")
    require(re.search(rb"(?m)^Exec=(/usr/bin/)?squeekboard(\s|$)",desktop),"OSK provider")
    for folder in ("/etc/xdg/autostart","/etc/phrog/autostart"):
        require(not exists(folder+"/fcitx5.desktop"),"no competing startup in "+folder)
    for service in ("sshd","usb-signaller","networkmanager","nftables"):
        require(exists("/etc/init.d/"+service) and any(
            exists("/etc/runlevels/"+r+"/"+service) for r in ("boot","default","sysinit")),
            "OpenRC "+service)
    db = read("/lib/apk/db/installed") or read("/usr/lib/apk/db/installed")
    pkgs = dict(re.findall(r"(?m)^P:([^\n]+)\nV:([^\n]+)",db.decode(errors="replace")))
    for name in ("device-xiaomi-lmi","squeekboard","networkmanager-wifi","py3-gobject3",
                 "firmware-xiaomi-lmi","linux-firmware-ath11k","postmarketos-usb-moded-default-profile-developer",
                 "phosh-mobile-settings","usb-signaller-openrc","phosh","networkmanager"):
        require(name in pkgs,name+" "+pkgs.get(name,"missing"))
    require(pkgs["device-xiaomi-lmi"]=="1-r14" and not {"stevia","postmarketos-usb-moded-default-profile-charging"}.intersection(pkgs),
            "B19 package and single USB/OSK defaults")
    print("PASS image files only. USB enumeration, Wi-Fi, Phosh and mobile data NOT TESTED on lmi.")

if __name__ == "__main__":
    source = Path(sys.argv[1])
    with tempfile.TemporaryDirectory() as tmp:
        with source.open("rb") as f:
            sparse = f.read(4)==bytes.fromhex("3aff26ed")
        if sparse:
            raw = Path(tmp)/"raw"
            subprocess.run(["simg2img",str(source),str(raw)],check=True)
            source = raw
        start = offset(source)
        print("root offset",start,"sparse",sparse,flush=True)
        root = Path(tmp)/"root"
        subprocess.run(["dd","if="+str(source),"of="+str(root),"bs=4M","iflag=skip_bytes",
                        "skip="+str(start),"conv=sparse","status=none"],check=True)
        audit(root)
