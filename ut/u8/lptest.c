#define _GNU_SOURCE
#include <stdint.h>
#include <string.h>
#include <openssl/sha.h>
#include <unistd.h>
#include <stdio.h>
#include <fcntl.h>
#include "lp.h"
int main(int argc,char**argv){
 if(argc!=2)return 1;
 int fd=open(argv[1],O_RDONLY);
 printf("%llu\n",(unsigned long long)locate(fd));return 0;
}
