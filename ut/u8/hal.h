#include "ipc.h"
#include <sys/wait.h>
#include "lp.h"
#include "screen.h"
static int panel,android_level,vendor_level,android_state,mir;
static pid_t container_pid;
static int halpipe=-1,phase,issue;
static void trace_android(void){
    if(halpipe<0)return;
    char b[4097];
    for(int i=0;i<64;i++){
        ssize_t n=read(halpipe,b,sizeof b-1);
        if(n<=0)break;
        b[n]=0;
        if(!phase)phase=1;
        if(strcasestr(b,"first stage")&&phase<2)phase=2;
        if(strcasestr(b,"second stage")&&phase<3)phase=3;
        if(strstr(b,"servicemanager")&&phase<4)phase=4;
        if(strstr(b,"graphics.composer"))phase=5;
        if(strcasestr(b,"fatal")||strstr(b,"<2>")||strstr(b,"<3>")||strstr(b,"failed")){
            if(strcasestr(b,"linker"))issue=1;
            else if(strcasestr(b,"selinux"))issue=2;
            else if(strcasestr(b,"mount"))issue=3;
            else if(strcasestr(b,"property"))issue=4;
            else if(strcasestr(b,"cgroup"))issue=5;
            else if(strcasestr(b,"permission denied")||strcasestr(b,"operation not permitted"))issue=6;
            else if(!issue)issue=7;
        }
#ifdef U8_SYNTHETIC_VM
        printf("HAL_HINT %.350s\n",b);
#endif
    }
}
static int tmp(const char *target){
    return mount("tmpfs",target,"tmpfs",MS_NOSUID|MS_NODEV,"size=96M,mode=755")==0;
}
static int ro_image(int file,uint64_t offset,uint64_t bytes,const char *target){
    int ctl=open("/dev/loop-control",O_RDWR|O_CLOEXEC);
    if(ctl<0||file<0)return 0;
    int i=ioctl(ctl,LOOP_CTL_GET_FREE,0);close(ctl);
    if(i<2||i>15)return 0;
    char path[40];
    snprintf(path,sizeof path,"/dev/loop%d",i);
    if(!ready(path))return 0;
    int lp=open(path,O_RDWR|O_CLOEXEC),ro=0;
    struct loop_info64 info={.lo_offset=offset,.lo_sizelimit=bytes,.lo_flags=LO_FLAGS_READ_ONLY|LO_FLAGS_AUTOCLEAR},readback;
    if(lp<0||ioctl(lp,LOOP_SET_FD,file)||ioctl(lp,LOOP_SET_STATUS64,&info)||
       ioctl(lp,LOOP_GET_STATUS64,&readback)||readback.lo_offset!=offset||readback.lo_sizelimit!=bytes||
       ioctl(lp,BLKROGET,&ro)||!ro)return 0;
    unsigned char sb[1024];
    if(pread(lp,sb,sizeof sb,1024)!=1024||sb[56]!=0x53||sb[57]!=0xef||
       !(sb[58]&1)||(sb[58]&2)||(sb[96]&4))return 0;
    if(mount(path,target,"ext4",MS_RDONLY|MS_NOSUID|MS_NODEV,"noload"))return 0;
    close(lp);close(file);return 1;
}
#define AROOT "/view/android"
static int vendor(void){
    DIR *d=opendir("/sys/class/block");
    if(!d)return 0;
    struct dirent *e;
    char b[2048],path[360];
    int fd=-1;
    while((e=readdir(d))){
        if(strncmp(e->d_name,"sd",2))continue;
        snprintf(path,sizeof path,"/sys/class/block/%s/uevent",e->d_name);
        if(!readval(path,b,sizeof b)||!strstr(b,"\nPARTNAME=super\n"))continue;
        if(fd>=0)return 1;
        snprintf(path,sizeof path,"/dev/%s",e->d_name);
        fd=open(path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    }
    closedir(d);
    if(fd<0)return 0;
    uint64_t n=0;
    if(ioctl(fd,BLKGETSIZE64,&n)||n!=9126805504ULL)return 1;
    uint64_t offset=locate(fd);
    if(!offset)return 2;
    if(!ro_image(fd,offset,1441759232,AROOT "/vendor"))return 3;
    FILE *f=fopen(AROOT "/vendor/build.prop","re");
    if(!f)f=fopen(AROOT "/vendor/etc/build.prop","re");
    if(!f)return 4;
    int model=0,sdk=0;
    while(fgets(b,sizeof b,f)){
        b[strcspn(b,"\r\n")]=0;
        if(!strcmp(b,"ro.product.vendor.device=lmi"))model=1;
        if(!strcmp(b,"ro.vendor.build.version.sdk=36"))sdk=1;
    }
    fclose(f);
    return model&&sdk?5:4;
}
static int android_mount(void){
    int fd=open("/lower/var/lib/lxc/android/android-rootfs.img",O_RDONLY|O_CLOEXEC|O_NOFOLLOW);
    if(!ro_image(fd,0,0,AROOT))return 0;
    if(!tmp(AROOT "/apex"))return 1;
    const char *names[]={"runtime","i18n"};
    uint64_t sizes[]={12607488,37965824};
    for(int i=0;i<2;i++){
        char source[160],dest[160];
        snprintf(source,sizeof source,AROOT "/system/apex/com.android.%s.apex",names[i]);
        snprintf(dest,sizeof dest,AROOT "/apex/com.android.%s",names[i]);
        if(mkdir(dest,0755)||!ro_image(open(source,O_RDONLY|O_NOFOLLOW|O_CLOEXEC),4096,sizes[i],dest))return i+2;
    }
    if(access(AROOT "/apex/com.android.runtime/bin/linker64",X_OK)||
       access(AROOT "/system/lib64/libcutils.so",R_OK))return 4;
    if(!tmp(AROOT "/linkerconfig")||!tmp(AROOT "/data")||!tmp(AROOT "/mnt"))return 5;
    vendor_level=vendor();
    return 6;
}
// Only curated character devices. No disk nodes, inherited disk fds, or raw storage mounts.
// Give Android a separate PID 1 and a private, networkless mount namespace.
static void hal_start(void){
    android_level=android_mount();
    printf("U8_ANDROID=%d VENDOR=%d PANEL=%d\n",android_level,vendor_level,panel);fflush(stdout);
    if(android_level!=6)return;
    if(!connect_ipc())ipc_errno=errno;
    printf("U8_BINDER=%d errno=%d\n",ipc_mask,ipc_errno);fflush(stdout);
    if(vendor_level!=5)return;
    if(ipc_mask!=7){android_state=1;return;}
    const char *devs[]={"ion","ashmem","sync","dma_heap/system","dma_heap/system-uncached",NULL};
    mkdir("/view/dev/dma_heap",0755);
    for(int i=0;devs[i];i++)if(node(devs[i])){
        char p[96];snprintf(p,sizeof p,"/view/dev/%s",devs[i]);
        chmod(p,0666);
    }
    if(access("/view/dev/binder",F_OK)||access("/view/dev/hwbinder",F_OK)){android_state=1;return;}
    mkdir("/view/dev/socket",0755);mkdir("/view/dev/__properties__",0755);
    // A private FIFO, never the host kernel log device.
    if(mkfifo("/view/dev/kmsg",0600)||
       (halpipe=open("/view/dev/kmsg",O_RDWR|O_NONBLOCK|O_CLOEXEC))<0){android_state=2;return;}
    container_pid=fork();
    if(container_pid<0){android_state=2;return;}
    if(container_pid){
        android_state=3;
        for(int k=0;k<30;k++){
            trace_android();
            siginfo_t info={0};
            if(!waitid(P_PID,container_pid,&info,WNOHANG|WEXITED|WNOWAIT)&&info.si_pid)break;
            if(!access("/view/dev/socket/property_service",F_OK)){sleep(6);break;}
            sleep(1);
        }
        return;
    }
    if(unshare(CLONE_NEWNS|CLONE_NEWPID|CLONE_NEWUTS|CLONE_NEWIPC|CLONE_NEWNET)||
       mount(NULL,"/",NULL,MS_PRIVATE|MS_REC,NULL))_exit(4);
    pid_t child=fork();
    if(child<0)_exit(4);
    if(child){
        int s;
        if(waitpid(child,&s,0)<0)_exit(4);
        char result[24];
        snprintf(result,sizeof result,"%d",WIFSIGNALED(s)?128+WTERMSIG(s):WEXITSTATUS(s));
        int out=open("/view/run/hal.exit",O_WRONLY|O_EXCL|O_CREAT|O_CLOEXEC,0600);
        if(out>=0){close(out);if(!put("/view/run/hal.exit",result))_exit(4);}
        if(WIFEXITED(s)&&WEXITSTATUS(s)==250)_exit(5);
        if(WIFEXITED(s)&&WEXITSTATUS(s)==251)_exit(6);
        _exit(WIFSIGNALED(s)?8:7);
    }
    int logfd=open("/view/run/hal.log",O_CREAT|O_EXCL|O_WRONLY|O_CLOEXEC,0600);
    if(logfd<0||dup2(logfd,STDOUT_FILENO)<0||dup2(logfd,STDERR_FILENO)<0)_exit(250);
    close(logfd);
    if(!tmp(AROOT "/metadata")||!tmp(AROOT "/cache"))_exit(250);
    if(mount("/view/dev",AROOT "/dev",NULL,MS_BIND|MS_REC,NULL)||
       mount("proc",AROOT "/proc","proc",SAFE_FLAGS,NULL)||
       mount("sysfs",AROOT "/sys","sysfs",SAFE_FLAGS,NULL)||
       chroot(AROOT)||chdir("/"))_exit(250);
    int drops[]={CAP_SYS_ADMIN,CAP_SYS_RAWIO,CAP_SYS_BOOT,CAP_MKNOD,CAP_SYS_MODULE,CAP_SYS_TIME,CAP_SYS_PTRACE,CAP_SYS_CHROOT};
    for(size_t i=0;i<sizeof drops/sizeof *drops;i++)
        if(prctl(PR_CAPBSET_DROP,drops[i],0,0,0))_exit(250);
    umask(0);
    char *env[]={"PATH=/system/bin:/vendor/bin","ANDROID_ROOT=/system","ANDROID_DATA=/data","container=lxc",NULL};
    execle("/system/bin/init","/init",(char*)NULL,env);
    perror("Android init");_exit(251);
}
static void finish_status(void){
    trace_android();
    int st;
    if(container_pid>0 && waitpid(container_pid,&st,WNOHANG)==container_pid)
        android_state=WIFEXITED(st)?WEXITSTATUS(st):8;
    else if(container_pid>0&&access("/view/dev/socket/property_service",F_OK)==0)android_state=9;
    char number[24];
    if(readval("/view/run/hal.exit",number,sizeof number))child_status=atoi(number);
    child_hint();
    FILE *f=fopen("/view/run/display.log","re");
    if(!f)return;
    char b[1024];
    while(fgets(b,sizeof b,f)){
        if(strstr(b,"mirserver: Starting")&&mir==0)mir=1;
        if(strstr(b,"libcutils.so")&&strstr(b,"not found"))mir=2;
        if(strstr(b,"Support priority: 0")&&mir!=2)mir=3;
        if(strstr(b,"Exception while creating graphics platform")&&mir<2)mir=4;
        if(strstr(b,"Listening on")||strstr(b,"Display configuration"))mir=5;
    }
    fclose(f);
}
