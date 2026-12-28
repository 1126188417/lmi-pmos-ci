// Standalone early boot diagnostic. Does not launch Android, systemd or repair tools.
#define _GNU_SOURCE
#include <sys/mount.h>
#include <sys/ioctl.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <sys/sysmacros.h>
#include <linux/fs.h>
#include <linux/loop.h>
#include <unistd.h>
#include <fcntl.h>
#include <dirent.h>
#include <errno.h>
#include <sys/klog.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

static int readval(const char *path, char *buf, size_t size) {
    int fd=open(path,O_RDONLY|O_CLOEXEC);
    if(fd<0) return 0;
    ssize_t n=read(fd,buf,size-1);
    close(fd);
    if(n<=0 || n==(ssize_t)size-1) return 0;
    buf[n]=0;
    return 1;
}
static int same(const char *path,const char *value) {
    char b[256];
    if(!readval(path,b,sizeof b)) return 0;
    b[strcspn(b,"\n")]=0;
    return !strcmp(b,value);
}
static int ready(const char *p) {
    for(int n=0;n<150;n++){
        if(!access(p,F_OK)) return 1;
        usleep(100000);
    }
    return 0;
}
static int put(const char *p,const char *v) {
    int fd=open(p,O_WRONLY|O_CLOEXEC);
    if(fd<0) return 0;
    ssize_t n=write(fd,v,strlen(v));
    close(fd);
    return n==(ssize_t)strlen(v);
}
// Only transmit fixed numeric fields, never log text or filesystem identifiers.
static int shell_ok, mount_errno, reason;
static uint32_t incompat;
static int host_present, control=999, crc32c;
#define SAFE_FLAGS (MS_RDONLY|MS_NOSUID|MS_NODEV|MS_NOEXEC)
static int directory(const char *path) {
    struct stat st;
    if(mkdir(path,0700) && errno!=EEXIST) return 0;
    return !lstat(path,&st) && S_ISDIR(st.st_mode);
}
// A new, known ext4 image in the initramfs. Never attach it over an existing loop.
static int control_ext4(int ctl) {
    int file=open("/control.img",O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    int idx=ioctl(ctl,LOOP_CTL_GET_FREE,0);
    if(file<0 || idx!=1 || !ready("/dev/loop1")) return 901;
    int fd=open("/dev/loop1",O_RDWR|O_CLOEXEC);
    if(fd<0 || ioctl(fd,LOOP_SET_FD,file)) return 902;
    int ro=0;
    struct loop_info64 st={.lo_flags=LO_FLAGS_READ_ONLY|LO_FLAGS_AUTOCLEAR};
    if(ioctl(fd,BLKROGET,&ro) || !ro || ioctl(fd,LOOP_SET_BLOCK_SIZE,4096UL) ||
       ioctl(fd,LOOP_SET_STATUS64,&st)) return 903;
    int res=0;
    if(mount("/dev/loop1","/ram-check","ext4",SAFE_FLAGS,"noload")) res=errno;
    else {
        if(!same("/ram-check/marker","LMI39D")) res=904;
        if(umount("/ram-check")) res=905;
    }
    close(fd); close(file);
    return res;
}
static void crypto_hint(void){
    if(!directory("/proc") || mount("proc","/proc","proc",SAFE_FLAGS,NULL)) return;
    FILE *f=fopen("/proc/crypto","r");
    if(!f) return;
    crc32c=1;
    char line[256];
    while(fgets(line,sizeof line,f)) {
        if(!strncmp(line,"name",4) && strstr(line,": crc32c\n")) crc32c=2;
    }
    fclose(f);
}
static int ext4_hint(void) {
    static char logbuf[262145];
    int n=klogctl(3,logbuf,sizeof(logbuf)-1);
    if(n<=0) return 99;
    logbuf[n]=0;
    static const char *const hints[]={
        "unsupported optional features","mount option","crc32c","checksum",
        "blocksize","block size","bad geometry","journal","unicode","encoding",
        "group descriptors","descriptor size","inode size","quota","encryption",
        "failed to load","I/O error","superblock","hash","orphan","casefold","feature"
    };
    int best=98;
    char *save=NULL;
    for(char *line=strtok_r(logbuf,"\n",&save);line;line=strtok_r(NULL,"\n",&save)){
        if(!strstr(line,"loop0p2")) continue;
        if(best==98) best=97;
        for(size_t i=0;i<sizeof(hints)/sizeof(hints[0]);i++)
            if((int)i+1<best && strcasestr(line,hints[i])) best=(int)i+1;
    }
    return best;
}
static void result(char id[64],int code){
    snprintf(id,64,"LMI39DS%02dU%dE%03dK%02dF%08XH%dR%03dC%d",code,shell_ok,mount_errno,reason,incompat,host_present,control,crc32c);
}
static int ubuntu(void);
static void notify(int code) {
    // NCM function only. No storage, shell, IP configuration or ADB.
    if(mount("configfs","/sys/kernel/config","configfs",0,NULL)) return;
    if(chdir("/sys/kernel/config/usb_gadget") || mkdir("u39",0700) || chdir("u39")) return;
    char id[64];
    result(id,code);
    if(!put("idVendor","0x1d6b") || !put("idProduct","0x0104") ||
       mkdir("strings/0x409",0700) || !put("strings/0x409/serialnumber",id) ||
       !put("strings/0x409/product",id) || !put("strings/0x409/manufacturer","Linux") ||
       mkdir("configs/c.1",0700) || mkdir("functions/ncm.usb0",0700) ||
       symlink("/sys/kernel/config/usb_gadget/u39/functions/ncm.usb0","configs/c.1/ncm.usb0")) return;
    for(int n=0;n<12;n++){
        DIR *d=opendir("/sys/class/udc");
        if(d){
            struct dirent *e;
            while((e=readdir(d))) if(e->d_name[0]!='.' && put("UDC",e->d_name)){
                closedir(d); return;
            }
            closedir(d);
        }
        sleep(1);
    }
}
static int check(void) {
    char b[1024];
    if(!ready("/dev/sda34") || !readval("/sys/class/block/sda34/uevent",b,sizeof b) ||
       !strstr(b,"\nPARTNAME=userdata\n")) return 11;
    int src=open("/dev/sda34",O_RDONLY|O_CLOEXEC|O_NOFOLLOW);
    unsigned long long bytes=0;
    int block=0;
    if(src<0 || ioctl(src,BLKGETSIZE64,&bytes) || bytes!=114898743296ULL ||
       ioctl(src,BLKSSZGET,&block) || block!=4096) return 12;
    // Use a free loop device backed by an O_RDONLY descriptor. Never alter the source.
    int ctl=open("/dev/loop-control",O_RDWR|O_CLOEXEC);
    int idx=ioctl(ctl,LOOP_CTL_GET_FREE,0);
    if(idx!=0 || !ready("/dev/loop0")) return 13;
    int lp=open("/dev/loop0",O_RDWR|O_CLOEXEC);
    if(lp<0 || ioctl(lp,LOOP_SET_FD,src)) return 14;
    struct loop_info64 s={.lo_flags=LO_FLAGS_READ_ONLY|LO_FLAGS_PARTSCAN|LO_FLAGS_AUTOCLEAR};
    int ro=0;
    if(ioctl(lp,BLKROGET,&ro) || !ro || ioctl(lp,LOOP_SET_BLOCK_SIZE,4096UL) ||
       ioctl(lp,LOOP_SET_STATUS64,&s) || ioctl(lp,LOOP_GET_STATUS64,&s) ||
       !(s.lo_flags & LO_FLAGS_READ_ONLY) || s.lo_offset || s.lo_sizelimit) return 15;
    if(!ready("/dev/loop0p2") || !same("/sys/class/block/loop0/queue/logical_block_size","4096") ||
       !same("/sys/class/block/loop0p1/start","16384") || !same("/sys/class/block/loop0p1/size","983040") ||
       !same("/sys/class/block/loop0p2/start","999424") || !same("/sys/class/block/loop0p2/size","223412144") ||
       !same("/sys/class/block/loop0p2/ro","1")) return 16;
    int p=open("/dev/loop0p2",O_RDONLY|O_CLOEXEC);
    unsigned char sb[1024];
    if(p<0 || ioctl(p,BLKROGET,&ro) || !ro || pread(p,sb,sizeof sb,1024)!=1024 ||
       sb[56]!=0x53 || sb[57]!=0xef || !(sb[58]&1) || (sb[58]&2) || (sb[96]&4)) return 17;
    memcpy(&incompat,sb+96,sizeof(incompat));
    // No host mounted while running the isolated RAM shell. Device fds are CLOEXEC.
    int rc=ubuntu();
    if(rc) return rc;
    shell_ok=1;
    struct stat node,opened;
    host_present=!lstat("/host",&node) && S_ISDIR(node.st_mode);
    if(!directory("/ram-check") || !directory("/b19-ro")) return 23;
    crypto_hint();
    control=control_ext4(ctl);
    if(control>=900) return 24;
    if(lstat("/dev/loop0p2",&node) || !S_ISBLK(node.st_mode) || fstat(p,&opened) ||
       node.st_rdev!=opened.st_rdev || ioctl(p,BLKROGET,&ro) || !ro) return 25;
    if(mount("/dev/loop0p2","/b19-ro","ext4",SAFE_FLAGS,"noload")){
        mount_errno=errno;
        reason=ext4_hint();
        return 18;
    }
    // Only test a known system path, then unmount.
    struct stat st;
    int ok=!lstat("/b19-ro/etc",&st) && S_ISDIR(st.st_mode);
    if(umount("/b19-ro") || !ok) return 19;
    close(p); close(lp); close(ctl); close(src);
    return 0;
}
static int ubuntu(void) {
    pid_t child=fork();
    if(child<0) return 21;
    if(!child){
        if(chroot("/ubuntu") || chdir("/")) _exit(126);
        char *env[]={"LC_ALL=C","PATH=/usr/bin",NULL};
        execle("/usr/bin/bash","bash","--noprofile","--norc","-c",
               "test -n \"$BASH_VERSION\" && echo U39_UBUNTU_ARM64 && exit 39",(char*)NULL,env);
        _exit(127);
    }
    int status;
    if(waitpid(child,&status,0)!=child || !WIFEXITED(status) || WEXITSTATUS(status)!=39) return 22;
    return 0;
}
int main(void) {
    if(getpid()!=1) return 90;
    int con=open("/dev/console",O_RDWR);
    if(con>=0){for(int i=0;i<3;i++) dup2(con,i);if(con>2)close(con);}
    // If the probe stalls after PID 1, attempt a normal reboot. No reboot mode override.
    pid_t guard=fork();
    if(guard==0){sleep(100);reboot(RB_AUTOBOOT);_exit(1);}
    int code=10;
    if(guard>0 && !mount("devtmpfs","/dev","devtmpfs",0,NULL) &&
       !mount("sysfs","/sys","sysfs",MS_NOSUID|MS_NODEV|MS_NOEXEC,NULL)){
        code=check();
        char id[64]; result(id,code); puts(id); fflush(stdout);
        notify(code);
    }
    sleep(30);
    reboot(RB_AUTOBOOT);
    for(;;) pause();
}
