#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/android/binderfs.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

int main(void) {
    const char *names[] = {"binder", "hwbinder", "vndbinder"};
    if (mkdir("/dev/binderfs",0755) && errno != EEXIST) return 1;
    if (mount("binder","/dev/binderfs","binder",MS_NOSUID|MS_NOEXEC,NULL) && errno != EBUSY) {
        for (int i=0;i<3;i++) {
            char p[64]; snprintf(p,sizeof p,"/dev/%s",names[i]);
            if (access(p,F_OK)) { perror(p); return 1; }
        }
        return 0;
    }
    int ctl=open("/dev/binderfs/binder-control",O_RDWR|O_CLOEXEC);
    if (ctl<0) { perror("binder-control"); return 1; }
    for (int i=0;i<3;i++) {
        struct binderfs_device req={0};
        char path[80],dest[64];
        snprintf(path,sizeof path,"/dev/binderfs/%s",names[i]);
        snprintf(dest,sizeof dest,"/dev/%s",names[i]);
        strcpy(req.name,names[i]);
        if (access(path,F_OK) && ioctl(ctl,BINDER_CTL_ADD,&req)) { perror("BINDER_CTL_ADD"); return 1; }
        struct stat st;
        if (stat(path,&st)) return 1;
        if (lstat(dest,&st)) {
            if (symlink(path,dest)) return 1;
        }
        if (chmod(path,0666)) return 1;
    }
    close(ctl);
    puts("lmi: Binder interfaces ready");
    return 0;
}
