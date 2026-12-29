// Private BinderFS instance for this boot. Do not expose binder-control in either guest.
#include <linux/android/binder.h>
#include <linux/android/binderfs.h>
static int ipc_mask,ipc_errno,child_status,log_hint;
static int connect_ipc(void){
    static const char *names[]={"binder","hwbinder","vndbinder"};
    const char *base="/ipc";
    int ctl=-1;
    if(mkdir(base,0700))return 0;
    if(mount("binder",base,"binder",MS_NOSUID|MS_NOEXEC,NULL)){
        if(errno!=ENODEV)return 0;
        base="/dev";
        puts("U8_IPC_LEGACY");
    }else{
        ctl=open("/ipc/binder-control",O_RDWR|O_NOFOLLOW|O_CLOEXEC);
        if(ctl<0)return 0;
        puts("U8_IPC_BINDERFS");
    }
    dev_t seen[3]={0};
    for(unsigned i=0;i<3;i++){
        char from[64],to[64];
        snprintf(from,sizeof from,"%s/%s",base,names[i]);
        snprintf(to,sizeof to,"/view/dev/%s",names[i]);
        struct stat st;
        if(lstat(from,&st)){
            if(ctl<0||errno!=ENOENT)return 0;
            struct binderfs_device req={0};
            strcpy(req.name,names[i]);
            if(ioctl(ctl,BINDER_CTL_ADD,&req)||lstat(from,&st))return 0;
        }
        if(!S_ISCHR(st.st_mode)){errno=ENODEV;return 0;}
        for(unsigned j=0;j<i;j++)if(seen[j]==st.st_rdev){errno=EEXIST;return 0;}
        seen[i]=st.st_rdev;
        int dst=open(to,O_CREAT|O_EXCL|O_NOFOLLOW|O_WRONLY|O_CLOEXEC,0600);
        if(dst<0)return 0;
        close(dst);
        if(mount(from,to,NULL,MS_BIND,NULL)||chmod(to,0666))return 0;
        int b=open(to,O_RDWR|O_NOFOLLOW|O_CLOEXEC);
        if(b<0)return 0;
        struct binder_version v={0};
        if(ioctl(b,BINDER_VERSION,&v))return 0;
        close(b);
        if(v.protocol_version!=BINDER_CURRENT_PROTOCOL_VERSION){errno=EPROTO;return 0;}
        ipc_mask|=1<<i;
    }
    if(ctl>=0)close(ctl);
    return 1;
}
// Internal log remains on tmpfs. Only a fixed category leaves the device.
static void child_hint(void){
    FILE *f=fopen("/view/run/hal.log","re");
    if(!f)return;
    char line[768];int n=0;
    while(n++<1000&&fgets(line,sizeof line,f)){
        if(strstr(line,"CANNOT LINK EXECUTABLE")||strstr(line,"linker:")){log_hint=2;break;}
        if(strcasestr(line,"permission denied")||strcasestr(line,"operation not permitted"))log_hint=3;
        else if(strcasestr(line,"no such file")&&log_hint<3)log_hint=4;
        else if(!log_hint)log_hint=1;
    }
    fclose(f);
}
