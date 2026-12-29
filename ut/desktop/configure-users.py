"""Configure initial local accounts in an offline rootfs without running target PAM."""
from pathlib import Path
import sys

root=Path(sys.argv[1])
password_hash=sys.argv[2]
assert password_hash.startswith('$6$')
passwd=(root/'etc/passwd').read_text().splitlines()
users={row.split(':')[0] for row in passwd}
assert 'phablet' in users
shadow=root/'etc/shadow'
rows=shadow.read_text().splitlines()
found=False
for i,row in enumerate(rows):
    fields=row.split(':')
    if fields[0]=='phablet':
        fields[1]=password_hash
        rows[i]=':'.join(fields)
        found=True
assert found
# write_text preserves the existing file ownership and mode.
shadow.write_text('\n'.join(rows)+'\n')
group=root/'etc/group'
rows=group.read_text().splitlines()
for i,row in enumerate(rows):
    fields=row.split(':')
    if fields[0] in ('video','input','render'):
        members=set(filter(None,fields[3].split(',')))
        members.update(users & {'phablet','lightdm'})
        fields[3]=','.join(sorted(members))
        rows[i]=':'.join(fields)
group.write_text('\n'.join(rows)+'\n')
print('Configured phablet PIN and display/input group membership for phablet and greeter')
