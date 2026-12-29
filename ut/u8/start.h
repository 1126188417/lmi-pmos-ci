#include <openssl/sha.h>

#include <sched.h>
#include <sys/prctl.h>
#include <linux/capability.h>
static int gpu,fb;
static int node(const char *name){
    char from[192],to[200]; struct stat st;
    snprintf(from,sizeof from,"/dev/%s",name);
    snprintf(to,sizeof to,"/view%s",from);
    if(lstat(from,&st)||!S_ISCHR(st.st_mode))return 0;
    return !mknod(to,S_IFCHR|0600,st.st_rdev);
}
#include "hal.h"
static int writefile(const char *path,const char *data){
    int f=open(path,O_CREAT|O_EXCL|O_WRONLY|O_CLOEXEC,0644);
    if(f<0)return 0;
    int ok=write(f,data,strlen(data))==(ssize_t)strlen(data);
    close(f);return ok;
}
static int start(void){
    if(mount("tmpfs","/view/run","tmpfs",MS_NODEV|MS_NOSUID,"mode=755,size=96M")||
       mount("tmpfs","/view/dev","tmpfs",MS_NOSUID,"mode=755,size=8M")||
       mount("tmpfs","/view/tmp","tmpfs",MS_NODEV|MS_NOSUID,"mode=1777,size=96M"))return 50;
    const char *nodes[]={"null","zero","full","random","urandom","tty","console","tty0","tty1","kgsl-3d0",NULL};
    for(int i=0;nodes[i];i++) node(nodes[i]);
    chmod("/view/dev/null",0666);chmod("/view/dev/zero",0666);
    chmod("/view/dev/random",0666);chmod("/view/dev/urandom",0666);
    mkdir("/view/dev/dri",0755);mkdir("/view/dev/input",0755);mkdir("/view/dev/graphics",0755);
    mkdir("/view/dev/pts",0755);mkdir("/view/dev/shm",01777);chmod("/view/dev/shm",01777);
    gpu=node("dri/card0")+2*node("dri/renderD128");
    fb=node("fb0")+2*node("graphics/fb0");
    for(int i=0;i<32;i++){char n[32];snprintf(n,sizeof n,"input/event%d",i);node(n);}
    if(mkdir("/view/run/u8",0755)||
       !writefile("/view/run/u8/default.target","[Unit]\nDescription=U8 desktop trial\nDefaultDependencies=no\nWants=trial.service\n")||
       !writefile("/view/run/u8/trial.service","[Unit]\nDescription=Lomiri trial\nDefaultDependencies=no\n[Service]\nType=simple\nExecStart=/usr/bin/bash /run/session\nStandardOutput=tty\nStandardError=tty\nTTYPath=/dev/console\n"))return 51;
    char script[8192];
    if(!readval("/session",script,sizeof script)||!writefile("/view/run/session",script))return 52;
    panel=screen();
    hal_start();
    pid_t supervisor=fork();
    if(supervisor<0)return 53;
    if(!supervisor){
        if(unshare(CLONE_NEWNS|CLONE_NEWPID|CLONE_NEWUTS|CLONE_NEWIPC|CLONE_NEWNET)||
           mount(NULL,"/",NULL,MS_PRIVATE|MS_REC,NULL))_exit(54);
        pid_t pid=fork();
        if(pid<0)_exit(54);
        if(pid){int status;if(waitpid(pid,&status,0)<0)_exit(55);_exit(55);}
        if(mount("proc","/view/proc","proc",MS_NODEV|MS_NOSUID|MS_NOEXEC,NULL)||
           mount("sysfs","/view/sys","sysfs",SAFE_FLAGS,NULL)||
           mount("cgroup2","/view/sys/fs/cgroup","cgroup2",MS_NODEV|MS_NOSUID|MS_NOEXEC,NULL)||
           mount("devpts","/view/dev/pts","devpts",MS_NOSUID|MS_NOEXEC,"newinstance,ptmxmode=0666,mode=620")){perror("U8 mounts");_exit(56);}
        if(chroot("/view")||chdir("/")||prctl(PR_CAPBSET_DROP,CAP_MKNOD,0,0,0))_exit(57);
        if(symlink("pts/ptmx","/dev/ptmx"))_exit(57);
        char *env[]={"PATH=/usr/sbin:/usr/bin:/sbin:/bin","container=u8","SYSTEMD_UNIT_PATH=/run/u8","SYSTEMD_GENERATOR_PATH=/dev/null","SYSTEMD_ENVIRONMENT_GENERATOR_PATH=/dev/null","SYSTEMD_LOG_TARGET=console","SYSTEMD_LOG_LEVEL=info","LC_ALL=C",NULL};
        execle("/usr/lib/systemd/systemd","systemd","--system","--unit=default.target","--log-target=console",(char*)NULL,env);
        _exit(58);
    }
    for(int i=0;i<55;i++){
        int status;
        if(waitpid(supervisor,&status,WNOHANG)==supervisor)return WIFEXITED(status)?WEXITSTATUS(status):59;
        trace_android();
        if(same("/view/run/progress","63"))break;
        sleep(1);
    }
    for(int i=63;i>=60;i--){char n[5];snprintf(n,sizeof n,"%d",i);if(same("/view/run/progress",n))return i;}
    return 59;
}
