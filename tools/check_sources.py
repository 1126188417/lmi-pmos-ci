from pathlib import Path
from hashlib import sha512
import re

root = Path("packages/device-xiaomi-lmi")
s = (root/"APKBUILD").read_text()
src = re.search(r'^source="\n([^"]+)"',s,re.M)[1].split()
sums = re.findall(r'^([0-9a-f]{128})  (.+)$',s,re.M)
assert [Path(x).name for x in src] == [name for h,name in sums], "abuild requires ordered checksums"
for x,(h,name) in zip(src,sums):
    assert sha512((root/x).read_bytes()).hexdigest()==h,x
print("PASS: ordered device sources", len(sums))
