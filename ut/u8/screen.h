// Temporary test pattern on a connected panel, using its own advertised mode.
#include <xf86drm.h>
#include <xf86drmMode.h>
#include <sys/mman.h>
static int screen(void){
    int f=open("/dev/dri/card0",O_RDWR|O_CLOEXEC);
    if(f<0)return 0;
    int result=1;
    drmModeRes *r=drmModeGetResources(f);
    if(!r)goto done;
    result=2;
    for(int i=0;i<r->count_connectors;i++){
        drmModeConnector *c=drmModeGetConnector(f,r->connectors[i]);
        if(!c||c->connection!=DRM_MODE_CONNECTED||!c->count_modes)continue;
        if(c->connector_type!=DRM_MODE_CONNECTOR_DSI && c->connector_type!=DRM_MODE_CONNECTOR_VIRTUAL)continue;
        result=3;
        uint32_t crtc=0;
        for(int j=0;j<c->count_encoders&&!crtc;j++){
            drmModeEncoder *e=drmModeGetEncoder(f,c->encoders[j]);
            if(!e)continue;
            crtc=e->crtc_id;
            for(int k=0;k<r->count_crtcs&&k<32&&!crtc;k++)
                if(e->possible_crtcs&(1U<<k))crtc=r->crtcs[k];
            drmModeFreeEncoder(e);
        }
        if(!crtc)continue;
        drmModeCrtc *old=drmModeGetCrtc(f,crtc);
        if(!old)continue;
        drmModeModeInfo mode=old->mode_valid?old->mode:c->modes[0];
        uint32_t w=mode.hdisplay,h=mode.vdisplay;
        if(!w||!h||w>4096||h>4096)continue;
        struct drm_mode_create_dumb b={.width=w,.height=h,.bpp=32};
        result=4;
        if(drmIoctl(f,DRM_IOCTL_MODE_CREATE_DUMB,&b)||b.pitch<w*4||b.size<(uint64_t)b.pitch*h||b.size>134217728)break;
        uint32_t id;
        result=5;
        if(drmModeAddFB(f,w,h,24,32,b.pitch,b.handle,&id))break;
        struct drm_mode_map_dumb m={.handle=b.handle};
        if(drmIoctl(f,DRM_IOCTL_MODE_MAP_DUMB,&m))break;
        unsigned char *p=mmap(NULL,b.size,PROT_READ|PROT_WRITE,MAP_SHARED,f,m.offset);
        if(p==MAP_FAILED)break;
        uint32_t colors[]={0xffcf4b18,0xff54244a,0xff168282};
        for(unsigned y=0;y<h;y++){
            uint32_t *row=(uint32_t *)(p+y*b.pitch);
            for(unsigned x=0;x<w;x++)row[x]=colors[y*3/h];
        }
        result=6;
        if(!drmModeSetCrtc(f,crtc,id,0,0,&c->connector_id,1,&mode)){
            result=7;
            sleep(4);
            if(old->mode_valid&&old->buffer_id)
                (void)drmModeSetCrtc(f,crtc,old->buffer_id,old->x,old->y,&c->connector_id,1,&old->mode);
        }
        munmap(p,b.size);
        (void)drmModeRmFB(f,id);
        break;
    }
done:
    close(f);return result;
}
