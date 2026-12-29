#define _GNU_SOURCE
#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>
#include <sys/syscall.h>
int main(void){
    char s[40];
    int binder=-1;
    FILE *idx=fopen("/binder-index","r");
    if(idx){if(fscanf(idx,"%d",&binder)!=1)return 2;fclose(idx);}
    for(int i=0;i<256;i++){
        snprintf(s,sizeof(s),"/modules/%d",i);
        int fd=open(s,O_RDONLY);
        if(fd<0)break;
        if(syscall(SYS_finit_module,fd,i==binder?"devices=binder,hwbinder,vndbinder":"",0))perror(s);
        close(fd);
    }
    execl("/init","/init",NULL);
    return 1;
}
