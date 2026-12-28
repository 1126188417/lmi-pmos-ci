"""U3.1: read only super LP metadata and selected vendor properties on lmi.
Standalone for python3 -I. No mount, file writes, network, subprocess or raw identifiers.
"""
import re
import hashlib
import json
import os
import stat
import struct
from pathlib import Path


def require(ok, msg):
    if not ok:
        raise ValueError(msg)


def checksum(buf, start):
    actual = hashlib.sha256(buf[:start]+bytes(32)+buf[start+32:]).digest()
    require(actual == buf[start:start+32], 'bad metadata digest')


def locate(read, capacity):
    geometry = read(4096, 52)
    require(struct.unpack_from('<II', geometry) == (0x616c4467, 52), 'geometry')
    checksum(geometry, 8)
    limit, slots, block = struct.unpack_from('<III', geometry, 40)
    require(512 <= limit <= 4194304 and 1 <= slots <= 8, 'metadata dimensions')
    first = read(12288, 128)
    magic, major, minor, size = struct.unpack_from('<IHHI', first)
    require(magic == 0x414c5030 and major == 10 and size in (128, 256), 'header')
    header = read(12288, size)
    checksum(header, 12)
    length, = struct.unpack_from('<I', header, 44)
    require(length <= limit-size, 'table bounds')
    tables = read(12288+size, length)
    require(hashlib.sha256(tables).digest() == header[48:80], 'tables digest')

    def table(offset, width):
        pos, count, stride = struct.unpack_from('<III', header, offset)
        require(stride == width and pos+count*stride <= length, 'descriptor')
        return [tables[pos+i*stride:pos+(i+1)*stride] for i in range(count)]

    parts, extents = table(80, 52), table(92, 24)
    devices = table(116, 64)
    require(len(devices)==1 and devices[0][24:60].rstrip(b'\0')==b'super', 'unexpected LP device')
    matches = []
    for rec in parts:
        name = rec[:36].split(b'\x00')[0].decode('ascii')
        if name != 'vendor':
            continue
        start, count = struct.unpack_from('<II', rec, 40)
        require(count == 1 and start < len(extents), 'vendor layout')
        sectors, kind, sector, source = struct.unpack('<QIQI', extents[start])
        off, length = sector*512, sectors*512
        require(not kind and not source and off >= 12288+2*slots*limit and
                off+length <= capacity and length == 1441759232, 'vendor bounds')
        matches.append((off,length))
    require(len(matches)==1, 'vendor not unique')
    return matches[0]


def read_properties(read, length):
    def u32(b, i):
        return struct.unpack_from('<I', b, i)[0]

    def u16(b, i):
        return struct.unpack_from('<H', b, i)[0]

    budget = 8*1024*1024
    def get(o, n):
        nonlocal budget
        budget -= n
        require(budget >= 0 and 0 <= o <= length-n and n > 0, 'read bounds')
        data = read(o, n)
        require(len(data)==n, 'short read')
        return data

    sb = get(1024, 1024)
    require(u16(sb,56)==0xef53 and u32(sb,24)==2, 'expected 4K ext4')
    flags = u32(sb,96)
    require(flags & 64 and not flags & (16 | 4), 'unsupported features or needs recovery')
    stride = u16(sb,254) if flags & 128 else 32
    per, size = u32(sb,40), u16(sb,88)
    require(per and stride in (32,64) and size in (128,256,512), 'inode geometry')

    def node(number, mode):
        require(1 <= number <= u32(sb,0), 'inode number')
        group, index = divmod(number-1, per)
        desc = get(4096+stride*group,stride)
        table = u32(desc,8)
        require(stride==32 or not u32(desc,40), 'inode table')
        ino = get(table*4096+size*index,size)
        require(u16(ino,0)&0xf000 == mode and u32(ino,32)&0x80000, 'unsupported inode')
        n = u32(ino,4)
        require(0<n<=1048576 and not u32(ino,108), 'inode size')
        out = bytearray()
        def walk(data, depth=None):
            magic,num,_,d = struct.unpack_from('<4H',data)
            require(magic==0xf30a and d<=2 and (depth is None or depth==d)
                    and 0<num<=(len(data)-12)//12, 'extent tree')
            for i in range(12,12+num*12,12):
                require(u32(data,i)*4096==len(out), 'extent gap')
                if d:
                    require(not u16(data,i+8), 'index high')
                    walk(get(u32(data,i+4)*4096,4096),d-1)
                else:
                    count = u16(data,i+4)
                    require(0<count<=256 and not u16(data,i+6), 'extent length')
                    out.extend(get(u32(data,i+8)*4096,count*4096))
        walk(ino[40:100])
        require(len(out)>=n, 'file length')
        return bytes(out[:n])

    def find(number,name):
        data = node(number,0x4000)
        pos = 0
        while pos < len(data):
            entry, step, count = struct.unpack_from('<IHB',data,pos)
            require(step>=8+count and pos+step<=len(data), 'directory record')
            if entry and data[pos+8:pos+8+count]==name:
                return entry
            pos += step
        return 0

    files = [find(2,b'build.prop')]
    etc = find(2,b'etc')
    if etc:
        files.append(find(etc,b'build.prop'))
    props = {}
    for f in filter(None,files):
        for line in node(f,0x8000).decode('utf-8','replace').splitlines():
            key, sep, value = line.partition('=')
            if sep and key.startswith('ro.'):
                props.setdefault(key,value.strip())
    result = {}
    for name,key,pattern in [
        ('release','ro.vendor.build.version.release',r'[0-9.]{1,12}'),
        ('sdk','ro.vendor.build.version.sdk',r'[0-9]{1,3}'),
        ('vndk','ro.vndk.version',r'[0-9]{1,3}'),
        ('first_api','ro.product.first_api_level',r'[0-9]{1,3}'),
        ('patch','ro.vendor.build.security_patch',r'\d{4}-\d\d-\d\d'),
        ('device','ro.product.vendor.device',r'lmi(?:in|pro)?'),
        ('platform','ro.board.platform',r'kona|sm8250')]:
        value = props.get(key,'')
        if re.fullmatch(pattern,value):
            result[name]=value
    fp = props.get('ro.vendor.build.fingerprint','')
    result['fingerprint_lmi']='/lmi:' in fp if fp else None
    result['has_build_prop']=any(files)
    return result


def main():
    path = Path('/dev/disk/by-partlabel/super')
    require(stat.S_ISBLK(path.stat().st_mode), 'not block device')
    with path.open('rb', buffering=0) as f:
        capacity = os.lseek(f.fileno(),0,os.SEEK_END)
        require(capacity==9126805504, 'unexpected super')
        base,length = locate(lambda o,n:os.pread(f.fileno(),n,o),capacity)
        return read_properties(lambda o,n:os.pread(f.fileno(),n,base+o),length)


if __name__=='__main__':
    try:
        print('U3.1 VENDOR',json.dumps(main(),sort_keys=True))
    except (OSError,ValueError,struct.error) as exc:
        print('U3.1 STOP',str(exc) if type(exc)==ValueError else type(exc).__name__)
        raise SystemExit(1)
