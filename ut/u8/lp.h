// Android LP slot zero. Accept only the single, linear vendor extent seen on lmi.
static unsigned u32(const void *p){uint32_t v;memcpy(&v,p,4);return v;}
static uint64_t u84(const void *p){uint64_t v;memcpy(&v,p,8);return v;}
static int valid(unsigned char *p,size_t n,int pos){
    unsigned char expected[32],got[32];
    memcpy(expected,p+pos,32);memset(p+pos,0,32);
    return SHA256(p,n,got)&&!memcmp(expected,got,32);
}
static int bounds(const unsigned char *d,unsigned width,unsigned n){
    return u32(d+8)==width && (uint64_t)u32(d)+(uint64_t)u32(d+4)*width<=n;
}
static uint64_t locate(int fd){
    unsigned char g[52],h[256],digest[32];
    static unsigned char t[4194304];
    if(pread(fd,g,52,4096)!=52||u32(g)!=0x616c4467||u32(g+4)!=52||
       !valid(g,52,8)||u32(g+44)!=2||u32(g+48)!=4096||u32(g+40)>sizeof t)return 0;
    if(pread(fd,h,256,12288)!=256||u32(h)!=0x414c5030||(u32(h+4)&65535)!=10)return 0;
    unsigned len=u32(h+8),n=u32(h+44);
    if((len!=128&&len!=256)||!valid(h,len,12)||n>sizeof t||n+len>u32(g+40)||
       pread(fd,t,n,12288+len)!=n||!SHA256(t,n,digest)||memcmp(digest,h+48,32)||
       !bounds(h+80,52,n)||!bounds(h+92,24,n)||!bounds(h+116,64,n)||u32(h+120)!=1||
       memcmp(t+u32(h+116)+24,"super",6))return 0;
    uint64_t off=0;
    for(unsigned i=0;i<u32(h+84);i++){
        unsigned char *r=t+u32(h+80)+52*i;
        if(memcmp(r,"vendor",7))continue;
        if(off||u32(r+44)!=1||u32(r+40)>=u32(h+96))return 0;
        unsigned char *e=t+u32(h+92)+24*u32(r+40);
        if(u84(e)!=1441759232/512||u32(e+8)||u32(e+20)||
           u84(e+12)>(9126805504ULL-1441759232)/512)return 0;
        off=u84(e+12)*512;
        if(off<12288+4*u32(g+40)||off%4096)return 0;
    }
    return off;
}
