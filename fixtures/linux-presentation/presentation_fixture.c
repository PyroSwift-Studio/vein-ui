#define _GNU_SOURCE
#include <wayland-client.h>
#include "xdg-shell-client-protocol.h"
#include "presentation-time-client-protocol.h"
#include "receipt125.h"
#ifdef VEIN125_CPU_PACKET
#include "cpu_packet.h"
#endif
#include <errno.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

typedef struct App App;
typedef struct {
    App *app;
    Receipt r;
    struct wl_buffer *buffer;
    struct wl_callback *frame;
    struct wp_presentation_feedback *feedback;
    void *pixels;
    size_t size;
    unsigned raw_presented,raw_discarded,output_events;
    uint32_t flags;
    bool cpu_packet_checked;
} Frame;
struct App {
    struct wl_display *display;
    struct wl_registry *registry;
    struct wl_compositor *compositor;
    struct wl_shm *shm;
    struct xdg_wm_base *wm;
    struct wl_surface *surface;
    struct xdg_surface *xdg;
    struct xdg_toplevel *top;
    struct wp_presentation *presentation;
    int32_t clock_id;
    bool configured,closed,format_ok;
    int width,height;
    uint64_t geometry_gen;
    Frame frames[2];
};
static bool supported_clock(int32_t id) {return id==CLOCK_MONOTONIC||id==CLOCK_MONOTONIC_RAW;}
static uint64_t clock_ns(int32_t id) {
    struct timespec t;
    if(!supported_clock(id)||clock_gettime(id,&t)||t.tv_sec<0||t.tv_nsec<0||t.tv_nsec>=1000000000||
       (uint64_t)t.tv_sec>(UINT64_MAX-(uint64_t)t.tv_nsec)/1000000000ull)return 0;
    return (uint64_t)t.tv_sec*1000000000ull+(uint64_t)t.tv_nsec;
}
static uint64_t mono(void) {return clock_ns(CLOCK_MONOTONIC);}
static const char *status(Status s) {
    switch(s) {case PENDING:return "PENDING";case UNKNOWN:return "UNKNOWN";case DROPPED:return "DROPPED";case DISPLAYED:return "DISPLAYED";}
    return "INVALID";
}
static void ping(void *data,struct xdg_wm_base *wm,uint32_t serial){(void)data;xdg_wm_base_pong(wm,serial);}
static const struct xdg_wm_base_listener wm_listener={.ping=ping};
static void shm_format(void *data,struct wl_shm *shm,uint32_t fmt) {
    App *a=data;(void)shm;if(fmt==WL_SHM_FORMAT_XRGB8888)a->format_ok=true;
}
static const struct wl_shm_listener shm_listener={.format=shm_format};
static void clock_evt(void *data,struct wp_presentation *p,uint32_t id) {
    App *a=data;(void)p;a->clock_id=(int32_t)id;
}
static const struct wp_presentation_listener presentation_listener={.clock_id=clock_evt};
static void global(void *data,struct wl_registry *reg,uint32_t name,const char *iface,uint32_t version) {
    App *a=data;
    if(!strcmp(iface,wl_compositor_interface.name)&&version>=4)
        a->compositor=wl_registry_bind(reg,name,&wl_compositor_interface,4);
    else if(!strcmp(iface,wl_shm_interface.name)) {
        a->shm=wl_registry_bind(reg,name,&wl_shm_interface,1);
        wl_shm_add_listener(a->shm,&shm_listener,a);
    } else if(!strcmp(iface,xdg_wm_base_interface.name)) {
        a->wm=wl_registry_bind(reg,name,&xdg_wm_base_interface,1);
        xdg_wm_base_add_listener(a->wm,&wm_listener,a);
    } else if(!strcmp(iface,wp_presentation_interface.name)) {
        a->presentation=wl_registry_bind(reg,name,&wp_presentation_interface,1);
        wp_presentation_add_listener(a->presentation,&presentation_listener,a);
    }
}
static void global_remove(void *d,struct wl_registry *r,uint32_t n){(void)d;(void)r;(void)n;}
static const struct wl_registry_listener registry_listener={.global=global,.global_remove=global_remove};
static void configured(void *d,struct xdg_surface *s,uint32_t serial) {
    App *a=d;xdg_surface_ack_configure(s,serial);a->configured=true;
}
static const struct xdg_surface_listener surface_listener={.configure=configured};
static void top_configure(void *d,struct xdg_toplevel *t,int32_t w,int32_t h,struct wl_array *states) {
    App *a=d;(void)t;(void)states;
    if(w>0&&h>0&&(a->width!=w||a->height!=h)) {
        if(w>2048||h>2048){a->closed=true;return;}
        a->width=w;a->height=h;a->geometry_gen++;
        for(unsigned i=0;i<2;i++)if(a->frames[i].r.status==PENDING)receipt_invalidate(&a->frames[i].r);
    }
}
static void top_close(void *d,struct xdg_toplevel *t){App *a=d;(void)t;a->closed=true;}
static const struct xdg_toplevel_listener top_listener={.configure=top_configure,.close=top_close};

static bool pump(App *a,int timeout_ms) {
    if(wl_display_dispatch_pending(a->display)<0)return false;
    while(wl_display_prepare_read(a->display)!=0)if(wl_display_dispatch_pending(a->display)<0)return false;
    int fd=wl_display_get_fd(a->display);int flush=wl_display_flush(a->display);
    if(flush<0&&errno!=EAGAIN){wl_display_cancel_read(a->display);return false;}
    struct pollfd p={.fd=fd,.events=POLLIN|(flush<0?POLLOUT:0)};
    int n=poll(&p,1,timeout_ms);
    if(n>0&&(p.revents&POLLIN)) {
        if(wl_display_read_events(a->display)<0)return false;
        return wl_display_dispatch_pending(a->display)>=0;
    }
    wl_display_cancel_read(a->display);
    if(n<0&&errno!=EINTR)return false;
    return !(p.revents&(POLLERR|POLLHUP|POLLNVAL));
}
static void frame_done(void *d,struct wl_callback *cb,uint32_t time) {
    Frame *f=d;(void)time;
    if(f->frame==cb) {receipt_frame_done(&f->r);f->frame=NULL;}
    wl_callback_destroy(cb);
}
static const struct wl_callback_listener frame_listener={.done=frame_done};
static void buffer_release(void *d,struct wl_buffer *b) {
    Frame *f=d;if(f->buffer==b)receipt_buffer_release(&f->r);
}
static const struct wl_buffer_listener buffer_listener={.release=buffer_release};
static void sync_output(void *d,struct wp_presentation_feedback *fb,struct wl_output *o) {
    Frame *f=d;(void)o;if(f->feedback==fb)f->output_events++;
}
static void presented(void *d,struct wp_presentation_feedback *fb,uint32_t hi,uint32_t lo,uint32_t nsec,
                      uint32_t refresh,uint32_t seqhi,uint32_t seqlo,uint32_t flags) {
    Frame *f=d;(void)refresh;(void)seqhi;(void)seqlo;
    f->raw_presented++;f->flags=flags;
    if(f->feedback==fb) {
        uint64_t id=wl_proxy_get_id((struct wl_proxy*)fb);
        FrameKey k=f->r.key;
        if(k.geometry_gen!=f->app->geometry_gen)receipt_invalidate(&f->r);
        receipt_presented(&f->r,k,id,f->app->clock_id,hi,lo,nsec,clock_ns(f->app->clock_id));
        f->feedback=NULL;
    }
    wp_presentation_feedback_destroy(fb);
}
static void discarded(void *d,struct wp_presentation_feedback *fb) {
    Frame *f=d;f->raw_discarded++;
    if(f->feedback==fb) {
        uint64_t id=wl_proxy_get_id((struct wl_proxy*)fb);
        receipt_discarded(&f->r,f->r.key,id);
        f->feedback=NULL;
    }
    wp_presentation_feedback_destroy(fb);
}
static const struct wp_presentation_feedback_listener feedback_listener={
    .sync_output=sync_output,.presented=presented,.discarded=discarded
};

static bool init_frame(App *a,Frame *f,uint32_t color,bool cpu_packet) {
    f->app=a;
    size_t stride=(size_t)a->width*4u;
    f->size=stride*(size_t)a->height;
    if(!stride||f->size>16u*1024u*1024u||f->size>INT32_MAX)return false;
    int fd=memfd_create("vein125-owned-buffer",MFD_CLOEXEC);
    if(fd<0)return false;
    if(ftruncate(fd,(off_t)f->size)){close(fd);return false;}
    f->pixels=mmap(NULL,f->size,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
    if(f->pixels==MAP_FAILED){f->pixels=NULL;close(fd);return false;}
    uint32_t *pix=f->pixels;
    if(cpu_packet){
#ifdef VEIN125_CPU_PACKET
        if(!vp_fixture(pix,f->size,a->width,a->height,color==0x0000c080u)){close(fd);return false;}
        f->cpu_packet_checked=true;
#else
        close(fd);return false;
#endif
    }else for(size_t i=0;i<f->size/4;i++)pix[i]=color;
    struct wl_shm_pool *pool=wl_shm_create_pool(a->shm,fd,(int32_t)f->size);
    close(fd);if(!pool)return false;
    f->buffer=wl_shm_pool_create_buffer(pool,0,a->width,a->height,(int32_t)stride,WL_SHM_FORMAT_XRGB8888);
    wl_shm_pool_destroy(pool);
    if(!f->buffer)return false;
    wl_buffer_add_listener(f->buffer,&buffer_listener,f);
    return true;
}
static bool submit(App *a,Frame *f,uint64_t serial,bool use_feedback) {
    FrameKey k={1,wl_proxy_get_id((struct wl_proxy*)a->surface),1,1,a->geometry_gen,serial,serial};
    uint64_t id=0;
    wl_surface_attach(a->surface,f->buffer,0,0);
    wl_surface_damage_buffer(a->surface,0,0,a->width,a->height);
    f->frame=wl_surface_frame(a->surface);
    if(!f->frame)return false;
    wl_callback_add_listener(f->frame,&frame_listener,f);
    if(use_feedback&&a->presentation) {
        f->feedback=wp_presentation_feedback(a->presentation,a->surface);
        if(!f->feedback)return false;
        id=wl_proxy_get_id((struct wl_proxy*)f->feedback);
        wp_presentation_feedback_add_listener(f->feedback,&feedback_listener,f);
    }
    f->r=receipt_begin(k,id,a->clock_id,supported_clock(a->clock_id)?a->clock_id:-2,clock_ns(a->clock_id));
    wl_surface_commit(a->surface);
    receipt_submitted(&f->r,wl_display_get_error(a->display)==0);
    return f->r.submitted;
}
static void destroy_surface(App *a) {
    if(a->top){xdg_toplevel_destroy(a->top);a->top=NULL;}
    if(a->xdg){xdg_surface_destroy(a->xdg);a->xdg=NULL;}
    if(a->surface){wl_surface_destroy(a->surface);a->surface=NULL;}
}
static void draw_record(const char *mode,App *a,Frame *f) {
    printf("{\"mode\":\"%s\",\"serial\":%llu,\"surface\":%llu,\"geometry_gen\":%llu,"
           "\"feedback_id\":%llu,\"clock_id\":%d,\"submitted\":%s,\"status\":\"%s\","
           "\"commit_ns\":%llu,\"presented_ns\":%llu,\"raw_presented\":%u,\"raw_discarded\":%u,"
           "\"frame_called\":%s,\"buffer_released\":%s,\"invalidated\":%s,\"flags\":%u,"
           "\"width\":%d,\"height\":%d",
           mode,(unsigned long long)f->r.key.serial,(unsigned long long)f->r.key.window,
           (unsigned long long)f->r.key.geometry_gen,(unsigned long long)f->r.feedback_id,f->r.clock_id,
           f->r.submitted?"true":"false",status(f->r.status),(unsigned long long)f->r.commit_ns,
           (unsigned long long)f->r.presented_ns,f->raw_presented,f->raw_discarded,
           f->r.frame_called?"true":"false",f->r.buffer_released?"true":"false",
           f->r.invalidated?"true":"false",f->flags,a->width,a->height);
    if(f->cpu_packet_checked)fputs(",\"cpu_packet_checked\":true",stdout);
    puts("}");
}
int main(int argc,char **argv) {
    if(argc!=2)return 2;
    const char *mode=argv[1];
    bool cpu_packet=false;
#ifdef VEIN125_CPU_PACKET
    cpu_packet=!strcmp(mode,"cpu-packet");
#endif
    bool positive=!strcmp(mode,"presented")||cpu_packet,unknown=!strcmp(mode,"no-feedback"),kill=!strcmp(mode,"destroy");
    if(!positive&&!unknown&&!kill)return 2;
    App a={.clock_id=-1,.width=240,.height=180,.geometry_gen=1};
    int rc=1;unsigned count=0;
    a.display=wl_display_connect(NULL);
    if(!a.display)goto out;
    a.registry=wl_display_get_registry(a.display);
    wl_registry_add_listener(a.registry,&registry_listener,&a);
    if(wl_display_roundtrip(a.display)<0||wl_display_roundtrip(a.display)<0||
       !a.compositor||!a.wm||!a.shm||!a.format_ok)goto out;
    if((positive||kill)&&(!a.presentation||!supported_clock(a.clock_id))) {rc=77;goto out;}
    a.surface=wl_compositor_create_surface(a.compositor);
    a.xdg=xdg_wm_base_get_xdg_surface(a.wm,a.surface);
    xdg_surface_add_listener(a.xdg,&surface_listener,&a);
    a.top=xdg_surface_get_toplevel(a.xdg);
    xdg_toplevel_add_listener(a.top,&top_listener,&a);
    xdg_toplevel_set_title(a.top,"Vein #125 owned presentation fixture");
    wl_surface_commit(a.surface);
    uint64_t deadline=mono()+3000000000ull;
    while(!a.configured&&!a.closed&&mono()<deadline)if(!pump(&a,50))goto out;
    if(!a.configured||a.closed)goto out;
    count=positive?2:1;
    for(unsigned i=0;i<count;i++) {
        Frame *f=&a.frames[i];
        if(!init_frame(&a,f,i?0x0000c080u:0x00204080u,cpu_packet)||!submit(&a,f,i+1,!unknown))goto out;
        if(kill) {receipt_invalidate(&f->r);destroy_surface(&a);}
        deadline=mono()+3000000000ull;
        while(mono()<deadline&&((f->r.status==PENDING)||(!kill&&!f->r.frame_called)))
            if(!pump(&a,20))goto out;
        receipt_timeout(&f->r);
        if(positive&&(f->r.status!=DISPLAYED||!f->raw_presented))goto out;
        if(unknown&&(f->r.status!=UNKNOWN||f->raw_presented||f->r.presented_ns))goto out;
        if(kill&&(f->r.status==DISPLAYED||!f->raw_discarded))goto out;
    }
    rc=0;
out:
    if(a.display) {
        destroy_surface(&a);
        uint64_t deadline=mono()+1000000000ull;
        while(mono()<deadline) {
            bool held=false;for(unsigned i=0;i<count;i++)if(a.frames[i].buffer&&!a.frames[i].r.buffer_released)held=true;
            if(!held||!pump(&a,20))break;
        }
        for(unsigned i=0;i<count;i++) {
            Frame *f=&a.frames[i];
            draw_record(mode,&a,f);
            if(f->feedback)wp_presentation_feedback_destroy(f->feedback);
            if(f->frame)wl_callback_destroy(f->frame);
            if(f->buffer)wl_buffer_destroy(f->buffer);
        }
        if(a.presentation)wp_presentation_destroy(a.presentation);
        if(a.shm)wl_shm_destroy(a.shm);
        if(a.wm)xdg_wm_base_destroy(a.wm);
        if(a.compositor)wl_compositor_destroy(a.compositor);
        if(a.registry)wl_registry_destroy(a.registry);
        wl_display_disconnect(a.display);
    }
    for(unsigned i=0;i<2;i++)if(a.frames[i].pixels)munmap(a.frames[i].pixels,a.frames[i].size);
    if(rc)fprintf(stderr,"fixture %s exit %d clock=%d configured=%d\n",mode,rc,a.clock_id,a.configured);
    return rc;
}
