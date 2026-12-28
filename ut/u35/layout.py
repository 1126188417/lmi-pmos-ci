"""Read only public B19 sysfs geometry. No block reads, shell, sudo or network."""
from pathlib import Path
import json, os, re

def read(path):
    try:
        return Path(path).read_text().strip()
    except OSError:
        return ''

def number(path):
    s=read(path)
    return int(s) if s.isdecimal() else None

def report():
    sys='/sys/class/block/'
    dev=sys+'loop0/'
    result={'source_ok':read(dev+'loop/backing_file')=='/dev/sda34'
            and os.path.realpath('/dev/disk/by-partlabel/userdata')=='/dev/sda34',
            'offset':number(dev+'loop/offset'),
            'sector':number(dev+'queue/logical_block_size'),
            'ufs_sector':number(sys+'sda/queue/logical_block_size'),
            'size512':number(dev+'size')}
    for i in (1,2):
        part='loop0p'+str(i)
        result[part]=[number(sys+part+'/'+field) for field in ('start','size')]
    for key in ('soc_id','revision'):
        for base in ('/sys/devices/soc0/','/sys/bus/soc/devices/soc0/'):
            value=read(base+key)
            if re.fullmatch(r'[0-9.]{1,15}',value):
                result[key]=value
                break
    for key in ('qcom,msm-id','qcom,board-id'):
        path=Path('/sys/firmware/devicetree/base')/key
        try:
            result[key]=path.read_bytes()[:64].hex()
        except OSError:
            result[key]=None
    stats=os.statvfs('/')
    result['free_MiB']=stats.f_bavail*stats.f_frsize//1048576
    return result

def geometry(r):
    if not r['source_ok'] or r['offset']!=0 or r['sector'] not in (512,4096):
        raise ValueError('source')
    a,b=r['loop0p1']
    c,d=r['loop0p2']
    if not (a>0 and b>0 and a+b<=c and d>0 and c+d<=r['size512']):
        raise ValueError('geometry')
    if any((v*512)%r['sector'] for v in (a,b,c,d)):
        raise ValueError('alignment')
    return dict(start_B=512*c,length_B=512*d)

if __name__=='__main__':
    r=report()
    try:
        r['p2']=geometry(r)
    except (TypeError,ValueError):
        r['p2']='unconfirmed'
    print('U3.5',json.dumps(r,sort_keys=True))
