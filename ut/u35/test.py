from layout import geometry
r=dict(source_ok=True,offset=0,sector=4096,size512=131072,loop0p1=[2048,8192],loop0p2=[12288,110592])
assert geometry(r)==dict(start_B=6291456,length_B=56623104)
for patch in [dict(source_ok=False),dict(offset=1),dict(sector=0),dict(loop0p2=[4096,32768]),
              dict(loop0p2=[12289,8192]),dict(loop0p2=[12288,0]),dict(size512=120000)]:
    try:
        geometry(dict(r,**patch))
    except ValueError:
        continue
    raise AssertionError(patch)
print('8 geometry tests passed')
