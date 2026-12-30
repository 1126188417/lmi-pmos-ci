const fs=require('fs'),z=require('zlib'),c=require('crypto')
const b=fs.readFileSync(process.argv[2]),assert=require('assert')
assert.equal(c.createHash('sha256').update(b).digest('hex'),'d4097709ed38892a381b8b44cba44c334be80ee9b8309250fbc3ed996a9adf8e')
const align=(x,a=4096)=>Math.ceil(x/a)*a, pad=(buf,a)=>Buffer.concat([buf,Buffer.alloc(align(buf.length,a)-buf.length)])
const k=b.readUInt32LE(8),o=4096+align(k),l=b.readUInt32LE(16),d=b.subarray(o+align(l)),r=z.gunzipSync(b.subarray(o,o+l))
const fat=Buffer.alloc(8388608)
fat.set([235,60,144]);fat.write("MSDOS5.0",3);fat.writeUInt16LE(512,11);fat[13]=2;fat[14]=1;fat[16]=2;fat.writeUInt16LE(512,17);fat.writeUInt16LE(16384,19);fat[21]=248;fat[22]=32;fat[24]=32;fat[26]=64;fat[36]=128;fat[38]=41;fat.writeUInt32LE(12345678,39);fat.write("LMIDIAG    FAT16   ",43);fat[510]=85;fat[511]=170
for(const f of [512,16896]){fat.writeUInt32LE(0xfffffff8,f);for(let i=2;i<1026;i++)fat.writeUInt16LE(i===1025?65535:i+1,f+2*i)}
let dir=65*512;fat.write('LMIDIAG    ',dir);fat[dir+11]=8;dir+=32;fat.write('LMID1   TXT',dir);fat[dir+11]=33;fat[dir+26]=2;fat.writeUInt32LE(1048576,dir+28)
const hex=x=>x.toString(16).padStart(8,'0')
const entry=pad(Buffer.from('070701'+[888888,0o100600,0,0,1,0,fat.length,0,0,0,0,9,0].map(hex).join('')+'lmi.disk\0'),4)
const mode=process.argv[3]||'test',root=process.argv[4]||'work/new',test=mode==='test'
const read=p=>fs.readFileSync(p),txt=p=>read(p).toString().replace(/\r/g,'')
for(const x of ['release.txt','kona-v2.1.dtb','lmi-sm8250-overlay.dtbo','modules.list']) assert(read('work/old/'+x).equals(read(root+'/'+x)),x)
const config=x=>txt(x+'/resolved.config').split('\n').filter(line=>line.startsWith('CONFIG_')).sort()
assert.deepStrictEqual(config(root),config('work/old'))
const mod=new Map(),tar=read(root+'/modules.tar')
for(let p=0;p<tar.length && tar[p];){
 const name=tar.toString('ascii',p,p+100).split('\0')[0],size=parseInt(tar.toString('ascii',p+124,p+136),8)
 assert(name.endsWith('.ko')&&size>0)
 mod.set('lib/modules/'+txt(root+'/release.txt').trim()+'/kernel/'+name,tar.subarray(p+512,p+512+size))
 p+=512+align(size,512)
}
assert.equal(mod.size,3)
let hook=txt('work/d2-fix')+'\n'+(test?txt('work/d2-diag'):'')
const chunks=test?[entry,fat]:[]
let init=false
for(let i=0;i<r.length-110;){
 assert.equal(r.toString('ascii',i,i+6),'070701')
 const n=x=>parseInt(r.toString('ascii',i+x,i+x+8),16),t=i+110+n(94),s=r.toString('ascii',i+110,t-1),p=align(t,4),end=align(p+n(54),4)
 let data=r.subarray(p,p+n(54))
 if(s==='init'){
  const old=data.toString(),sh=old.replace('# Move /run to the root',()=>hook+'\n# Move /run to the root')
  assert(sh.length>old.length);data=Buffer.from(sh);init=true
  fs.writeFileSync('work/d2-expanded',sh)
 }else if(mod.has(s)){
  const m=mod.get(s)
  assert(m.includes(Buffer.from('vermagic='+txt(root+'/release.txt').trim())))
  console.log(s, data.equals(m)?'same':'rebuilt')
  data=m;mod.delete(s)
 }
 const header=Buffer.from(r.subarray(i,p));header.write(hex(data.length),54)
 chunks.push(header,pad(data,4))
 if(s==='TRAILER!!!')break
 i=end
}
assert(init&&!mod.size)
const out=Buffer.concat(chunks)
const dtb=d.subarray(0,b.readUInt32LE(1648))
assert(dtb.equals(b.subarray(4096+k-dtb.length,4096+k)))
const gz=root==='work/old'?b.subarray(4096,4096+k-dtb.length):read(root+'/Image.gz')
const img=z.gunzipSync(gz)
assert.equal(img.toString('ascii',56,60),'ARMd')
assert(img.includes(Buffer.from(txt(root+'/release.txt').trim())))
const kernel=Buffer.concat([gz,dtb])
b.writeUInt32LE(kernel.length,8)
const ram=z.gzipSync(pad(out,512),{level:9}),u=x=>{let t=Buffer.alloc(4);t.writeUInt32LE(x);return t}
assert(align(ram.length)<16777216)
b.writeUInt32LE(ram.length,16)
const h=c.createHash('sha1')
for(const part of [kernel,ram,Buffer.alloc(0),Buffer.alloc(0),dtb])h.update(part).update(u(part.length))
h.digest().copy(b,576)
const res=Buffer.concat([b.subarray(0,4096),pad(kernel,4096),pad(ram,4096),d])
assert(res.length<134217728)
const dest=test?'work/d2.img':'work/d2-boot.img'
fs.writeFileSync(dest,res)
console.log(c.createHash('sha256').update(res).digest('hex'))
