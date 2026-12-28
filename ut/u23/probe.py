"""lmi U3, B19 only. Read partition names, boot prefix and super metadata.
No mounts, subprocesses, networking, file writes or personal partition reads.
"""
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


def inspect(read, capacity):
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
    report = {'metadata_slot': 0, 'slot_count': slots, 'block': block}
    for rec in parts:
        name = rec[:36].split(b'\x00')[0].decode('ascii')
        if name not in ('vendor', 'vendor_a', 'vendor_b', 'odm', 'system', 'product'):
            continue
        start, count = struct.unpack_from('<II', rec, 40)
        require(start+count <= len(extents), 'extent bounds')
        total = 0
        fs = 'unknown'
        for i, rec2 in enumerate(extents[start:start+count]):
            sectors, kind, sector, source = struct.unpack('<QIQI', rec2)
            total += sectors * 512
            if i or not name.startswith('vendor') or kind or source or sectors < 4:
                continue
            off = sector*512
            require(off >= 12288+2*slots*limit and off+sectors*512 <= capacity, 'vendor bounds')
            sb = read(off+1024, 60)
            if sb[56:58] == b'\x53\xef':
                fs = 'ext family'
            elif sb[:4] == b'\xe2\xe1\xf5\xe0':
                fs = 'erofs'
        report[name] = {'bytes': total, 'extents': count}
        if name.startswith('vendor'):
            report[name]['fs_hint'] = fs
    return report


def main():
    labels = Path('/dev/disk/by-partlabel')
    result = {}
    for name in ('boot','boot_a','boot_b','dtbo','vendor_boot','recovery','super','vendor','vbmeta'):
        path = labels / name
        if not path.exists():
            continue
        require(stat.S_ISBLK(path.stat().st_mode), 'not block device')
        with path.open('rb', buffering=0) as f:
            capacity = os.lseek(f.fileno(), 0, os.SEEK_END)
            result[name] = capacity
            if name == 'boot':
                prefix = os.pread(f.fileno(), 44, 0)
                if prefix.startswith(b'ANDROID!'):
                    result['current_boot_header'] = struct.unpack_from('<I',prefix,40)[0]
            if name == 'super':
                try:
                    result['lp'] = inspect(lambda o,n: os.pread(f.fileno(),n,o), capacity)
                except (ValueError, OSError, struct.error):
                    result['lp'] = 'unconfirmed'
    print('U3 read-only',json.dumps(result,sort_keys=True))


if __name__ == '__main__':
    main()
