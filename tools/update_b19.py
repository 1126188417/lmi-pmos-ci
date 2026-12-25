from pathlib import Path
from hashlib import sha512
import re
d = Path("packages/device-xiaomi-lmi")
p = d / "APKBUILD"
s = p.read_text()
files = {"lmi-connect.py":"/usr/bin/lmi-connect",
         "lmi-connect.desktop":"/usr/share/applications/lmi-connect.desktop",
         "00-lmi-usb.conf":"/etc/ssh/sshd_config.d/00-lmi-usb.conf",
         "95_lmi.gschema.override":"/usr/share/glib-2.0/schemas/95_lmi.gschema.override"}
if "pkgrel=13" in s:
    s = s.replace("pkgrel=13","pkgrel=14").replace('source="\n','source="\n' + ''.join('\t'+f+'\n' for f in files))
    s = s.replace('\t# fcitx5 native Wayland Chinese input', ''.join(
        f'\tinstall -Dm{755 if f=="lmi-connect.py" else 644} "$srcdir/{f}" "$pkgdir{t}"\n' for f,t in files.items())+
        '\n\t# Keep pinyin available for manual testing, but do not compete with the OSK.')
    s = s.replace('\tfont-noto-cjk\n','\tfont-noto-cjk\n\tpython3\n\tpy3-gobject3\n\tgtk+3.0\n\tsqueekboard\n')
    s = re.sub(r'^# \tinstall -Dm644 "\$srcdir/fcitx5.desktop".*\n# .*\n','',s,flags=re.M)
for name in [*files, "60_lmi.nft"]:
    sig = sha512((d/name).read_bytes()).hexdigest()+'  '+name
    s, count = re.subn('^[0-9a-f]{128}  '+re.escape(name)+'$',sig,s,flags=re.M)
    if not count: s = s.replace('sha512sums="\n','sha512sums="\n'+sig+'\n')
# abuild consumes one digest per source in order, regardless of the printed name.
src = re.search(r'^source="\n([^"]+)"',s,re.M)[1].split()
sums = {n:h for h,n in re.findall(r'^([0-9a-f]{128})  (.+)$',s,re.M)}
lines = [sums[Path(x).name]+"  "+Path(x).name for x in src]
assert len(lines)==len(sums)
s = s.split('sha512sums="')[0] + 'sha512sums="\n' + '\n'.join(lines) + '\n"\n'
p.write_text(s)
