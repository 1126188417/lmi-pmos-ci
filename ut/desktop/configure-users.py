"""Configure initial local accounts in an offline rootfs without running target PAM."""
from pathlib import Path
import sys

root=Path(sys.argv[1])
password_hash=sys.argv[2]
assert password_hash.startswith('$6$')
databases=[root/'etc',root/'var/lib/extrausers']
passwd=[]
for db in databases:
    if (db/'passwd').exists(): passwd.extend((db/'passwd').read_text().splitlines())
users={row.split(':')[0] for row in passwd}
assert 'phablet' in users
found=False
for db in databases:
    shadow=db/'shadow'
    if not shadow.exists(): continue
    rows=shadow.read_text().splitlines()
    changed=False
    for i,row in enumerate(rows):
        fields=row.split(':')
        if fields[0]=='phablet':
            fields[1]=password_hash
            rows[i]=':'.join(fields)
            found=changed=True
    if changed: shadow.write_text('\n'.join(rows)+'\n')
assert found
for db in databases:
    for name in ('group','gshadow'):
        group=db/name
        if not group.exists(): continue
        rows=group.read_text().splitlines()
        for i,row in enumerate(rows):
            fields=row.split(':')
            if fields[0] in ('video','input','render'):
                members=set(filter(None,fields[3].split(',')))
                members.update(users & {'phablet','lightdm'})
                fields[3]=','.join(sorted(members))
                rows[i]=':'.join(fields)
        # Preserve the existing ownership and modes, especially extrausers/shadow.
        group.write_text('\n'.join(rows)+'\n')
assert 'extrausers' in (root/'etc/nsswitch.conf').read_text()
print('Configured phablet PIN and display/input group membership for phablet and greeter')
