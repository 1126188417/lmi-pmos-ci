"""Inspect only a generic Ubuntu archive. Never fetch a reference device image."""
import json, hashlib, re, tarfile, sys
from urllib.request import urlopen
from pathlib import Path

HOST='https://system-image.ubports.com/'
def fetch(path):
    if '..' in path or not re.fullmatch(r'[A-Za-z0-9/_.+-]+',path):
        raise ValueError(path)
    res=urlopen(HOST+path.lstrip('/'),timeout=90)
    if not res.url.startswith('https://'):
        raise ValueError('insecure redirect')
    return res

def select(channels):
    print('channels',list(channels)[:60])
    for name in sorted(channels,key=lambda n:('stable' not in n,n)):
        if '24.04' not in name or 'stable' not in name:
            continue
        devices=channels[name].get('devices',{})
        print(name, list(devices)[:45])
        for ref in ('halium_arm64','FP4','fp4','surya','fajita','enchilada','alioth','sargo','bonito','miatoll','beryllium','kebab','FP5','fp5'):
            if ref not in devices:
                continue
            idx=devices[ref]['index']
            images=json.load(fetch(idx))['images']
            for image in sorted(images,key=lambda i:i['version'],reverse=True):
                if image['type']!='full':
                    continue
                print(ref,[f['path'] for f in image['files']])
                for f in image['files']:
                    if Path(f['path']).name.startswith('ubuntu-') and f['path'].endswith('.tar.xz'):
                        return name,ref,idx,image['version'],f
                break
    raise RuntimeError('no generic archive resolved')

if __name__=='__main__':
    name,ref,idx,v,f=select(json.load(fetch('channels.json')))
    print(name,ref,v,f,flush=True)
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
        for m in archive:
            p=m.name.removeprefix('./').lstrip('/').removeprefix('system/')
            if '..' in Path(m.name).parts:
                raise ValueError('path traversal')
            if not m.isfile(): continue
            if p in ('usr/bin/bash','bin/bash','usr/lib/systemd/systemd','lib/systemd/systemd'):
                head=archive.extractfile(m).read(20)
                if head[:6]==b'\x7fELF\x02\x01' and head[18:20]==b'\xb7\x00':
                    found.add('arm64')
            if p.startswith('usr/bin/lomiri'): found.add('lomiri')
            if p in ('usr/lib/os-release','etc/os-release'):
                data=archive.extractfile(m).read(8192)
                print(data[:250])
                if b'24.04' in data or b'noble' in data: found.add('noble')
    print(sorted(found))
    if found!={'arm64','lomiri','noble'}: raise ValueError('rootfs identity')
    Path('rootfs.json').write_text(json.dumps(dict(channel=name,index=idx,reference=ref,version=v,
        archive=f,checks=sorted(found),signature_verified=False,lmi_vendor_verified=False),indent=2))
