"""Inspect only a generic Ubuntu archive. Never fetch a reference device image."""
import json, hashlib, re, tarfile, sys
from urllib.request import urlopen
from pathlib import Path

HOST='https://system-image.ubports.com/'
def canonical(name):
    path=Path(name)
    if path.is_absolute() or '..' in path.parts:
        raise ValueError('unsafe archive path')
    return path.as_posix().removeprefix('system/')

def fetch(path):
    if '..' in path or not re.fullmatch(r'[A-Za-z0-9/_.+-]+',path):
        raise ValueError(path)
    res=urlopen(HOST+path.lstrip('/'),timeout=90)
    if not res.url.startswith('https://'):
        raise ValueError('insecure redirect')
    return res

def select(channels):
    name='24.04-2.x/arm64/android9plus/stable'
    archive='/pool/rootfs-e55afe7d9175080db4c0422876f2a9478592bc1205541bf8853a4a6ae0797469.tar.xz'
    hits=[]
    for ref in ('FP4','surya'):
        idx=channels[name]['devices'][ref]['index']
        images=json.load(fetch(idx))['images']
        for image in sorted(images,key=lambda i:i['version'],reverse=True):
            if image['type']=='full':
                files=[f for f in image['files'] if f['path']==archive]
                if len(files)==1:
                    hits.append((idx,image['version'],files[0]))
                    break
    if len(hits)!=2 or hits[0][2]['checksum']!=hits[1][2]['checksum']:
        raise RuntimeError('shared rootfs missing or conflicting')
    return name,['FP4','surya'],[h[0] for h in hits],[h[1] for h in hits],hits[0][2]

if __name__=='__main__':
    name,ref,idx,v,f=select(json.load(fetch('channels.json')))
    print(name,ref,v,f,flush=True)
    if f['checksum']!='78c2886e373f30d4e71acba7265d14a7e1bea9987628220f32604d2b32e8b4db':
        raise ValueError('pinned digest mismatch')
    target=Path(sys.argv[1])
    if not 0<f['size']<3*1024**3:
        raise ValueError('size')
    h=hashlib.sha256()
    with fetch(f['path']) as src,target.open('xb') as dst:
        while chunk:=src.read(1024**2):
            if dst.tell()+len(chunk)>f['size']:
                raise ValueError('overflow')
            h.update(chunk)
            dst.write(chunk)
    if target.stat().st_size!=f['size'] or h.hexdigest()!=f['checksum']:
        raise ValueError('archive digest or size')
    found=set()
    with tarfile.open(target,'r|xz') as archive:
        for number,m in enumerate(archive):
            if number<10 or m.size>150000000: print(m.name,m.size)
            p=canonical(m.name)

            if not m.isfile(): continue
            if p in ('usr/bin/bash','bin/bash','usr/lib/systemd/systemd','lib/systemd/systemd'):
                head=archive.extractfile(m).read(20)
                if head[:6]==b'\x7fELF\x02\x01' and head[18:20]==b'\xb7\x00':
                    found.add('arm64')
            if p.startswith('usr/bin/lomiri'): print(p)
            if p in ('usr/bin/lomiri','usr/libexec/lomiri/lomiri','usr/share/wayland-sessions/lomiri.desktop'): found.add('lomiri')
            if p=='var/lib/dpkg/status':
                for pkg in archive.extractfile(m).read(64000000).split(b'\n\n'):
                    if pkg.startswith(b'Package: lomiri\n') and b'Status: install ok installed' in pkg:
                        found.add('lomiri')
                        print(pkg[:220])
            if p in ('usr/lib/os-release','etc/os-release'):
                data=archive.extractfile(m).read(8192)
                print(data[:250])
                if b'24.04' in data or b'noble' in data: found.add('noble')
    print(sorted(found))
    if found!={'arm64','lomiri','noble'}: raise ValueError('rootfs identity')
    Path('rootfs.json').write_text(json.dumps(dict(channel=name,index=idx,reference=ref,version=v,
        archive=f,checks=sorted(found),signature_verified=False,lmi_vendor_verified=False),indent=2))
