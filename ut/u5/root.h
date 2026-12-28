// RAM-only service trial with private PID 1.
#define OPENSSL_API_COMPAT 0x10100000L
#include <openssl/sha.h>
#include "pin.h"
static int verified,overlay_ok,os_ok;
static int digest_ok(int fd) {
    static unsigned char buf[1024*1024];
    unsigned char digest[32];
    SHA256_CTX ctx;
    if(!SHA256_Init(&ctx)) return 0;
    ssize_t n;
    while((n=read(fd,buf,sizeof buf))>0)
        if(!SHA256_Update(&ctx,buf,n)) return 0;
    if(n || !SHA256_Final(digest,&ctx)) return 0;
    char hex[65];
    for(int i=0;i<32;i++) snprintf(hex+2*i,3,"%02x",digest[i]);
    return !strcmp(hex,ROOT_HASH);
}
static int trial(int ctl){
    int dir=open("/b19-ro",O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    const char *parts[]={"home","user"};
    for(int i=0;i<2;i++){
        if(dir<0) return 31;
        int sub=openat(dir,parts[i],O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
        close(dir); dir=sub;
    }
    if(dir<0) return 31;
    int file=openat(dir,"lmi-u4.ext4",O_RDONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC);
    close(dir);
    struct stat st;
    if(file<0 || fstat(file,&st) || !S_ISREG(st.st_mode) || st.st_nlink!=1 ||
       st.st_size!=4294967296LL) return 32;
    if(!digest_ok(file)) return 33;
    verified=1;
    if(ioctl(ctl,LOOP_CTL_GET_FREE,0)!=1 || !ready("/dev/loop1")) return 34;
    int fd=open("/dev/loop1",O_RDWR|O_CLOEXEC);
    if(fd<0 || ioctl(fd,LOOP_SET_FD,file)) return 35;
    int ro=0;
    struct loop_info64 info={.lo_flags=LO_FLAGS_READ_ONLY|LO_FLAGS_AUTOCLEAR};
    if(ioctl(fd,BLKROGET,&ro)||!ro||ioctl(fd,LOOP_SET_STATUS64,&info)) return 36;
    if(!directory("/lower")||!directory("/view")||!directory("/ram")) return 37;
    if(mount("/dev/loop1","/lower","ext4",MS_RDONLY|MS_NODEV|MS_NOSUID,"noload")){
        mount_errno=errno; return 38;
    }
    if(mount("tmpfs","/ram","tmpfs",MS_NODEV|MS_NOSUID,"size=768M")||
       !directory("/ram/u")||!directory("/ram/w")) return 39;
    if(chmod("/ram/u",0755))return 39;
    const char *root="/lower";
    if(!mount("overlay","/view","overlay",MS_NODEV|MS_NOSUID,
       "lowerdir=/lower,upperdir=/ram/u,workdir=/ram/w")){
        root="/view"; overlay_ok=1;
    }else mount_errno=errno;
    pid_t child=fork();
    if(child<0) return 40;
    if(!child){
        if(chroot(root)||chdir("/")) _exit(41);
        char *env[]={"LC_ALL=C","PATH=/usr/bin:/bin",NULL};
        execle("/usr/bin/bash","bash","--noprofile","--norc","-c",
            "test -n \"$BASH_VERSION\" || exit 43; "
            "test -s /var/lib/lxc/android/android-rootfs.img || exit 44; "
            "/usr/lib/systemd/systemd --version || exit 45; "
            "echo U4_NOBLE_EXEC_OK",(char*)NULL,env);
        _exit(42);
    }
    int status;
    if(waitpid(child,&status,0)!=child || !WIFEXITED(status)) return 46;
    if(WEXITSTATUS(status)) return WEXITSTATUS(status);
    os_ok=1; if(overlay_ok)return start();
    if((overlay_ok && umount("/view")) || umount("/ram") || umount("/lower")) return 47;
    close(fd);close(file);
    return overlay_ok?0:48;
}
