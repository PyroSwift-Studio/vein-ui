/* First CPU packet-to-wl_shm seam: exact pinned QuadInst ABI + #148 core.
 * Opaque flat quads only; no text, strokes, bands, radii, image or overlay.
 * No host/receipt/OS dependency; output is untouched on refusal. */
#ifndef VEIN125_CPU_PACKET_H
#define VEIN125_CPU_PACKET_H
#include "mac/ui_types.h"
#include "ui_clips.h"
#include "ui_cpu_raster.h"
#include <stdlib.h>

enum { VEIN125_QUAD_CAP=16, VEIN125_CPU_DIM=2048 };
static inline UiCpuRect vp_rect(blood_f32x4 r){return (UiCpuRect){r[0],r[1],r[2],r[3]};}
static inline bool vp_zero(blood_f16x4 v){return v[0]==0&&v[1]==0&&v[2]==0&&v[3]==0;}
static inline float vp_srgb(float x){return x<=.0031308f?12.92f*x:1.055f*powf(x,1.f/2.4f)-.055f;}
static inline uint32_t vp_xrgb(UiCpuPixel p){
    return 0xff000000u | ((uint32_t)ui_cpu_byte(vp_srgb((float)p.r/255))<<16) |
        ((uint32_t)ui_cpu_byte(vp_srgb((float)p.g/255))<<8) | ui_cpu_byte(vp_srgb((float)p.b/255));
}
static inline bool vp_validate(const QuadInst *q,const ClipRect *clips,size_t cn){
    if(q->kind||!vp_zero(q->radii)||!vp_zero(q->border)||!vp_zero(q->shadow)||!vp_zero(q->second_ink)||
       !ui_cpu_rect_valid(vp_rect(q->rect))||q->fill[3]!=1 ||
       (q->flags&~(UI_FLAG_CLIP_INDEX|0xffff0000u)))return false;
    for(unsigned j=0;j<3;j++)if(!isfinite((float)q->fill[j])||q->fill[j]<0||q->fill[j]>1)return false;
    if(q->flags&UI_FLAG_CLIP_INDEX){
        uint32_t i=q->flags>>16;
        return clips&&i<cn&&ui_cpu_rect_valid(vp_rect(clips[i].rect));
    }
    return q->flags==0&&ui_cpu_rect_valid(vp_rect(q->clip));
}
static inline bool vp_render(uint32_t *dst,size_t bytes,int w,int h,float scale,
                             const QuadInst *quads,size_t qn,const ClipRect *clips,size_t cn){
    if(!dst||!quads||!qn||qn>VEIN125_QUAD_CAP||cn>VEIN125_QUAD_CAP||
       w<=0||h<=0||w>VEIN125_CPU_DIM||h>VEIN125_CPU_DIM||
       !isfinite(scale)||scale<.5f||scale>4||bytes!=(size_t)w*h*4)return false;
#if defined(__BYTE_ORDER__) && __BYTE_ORDER__ != __ORDER_LITTLE_ENDIAN__
    return false; /* first fixture intentionally supports little-endian XRGB8888 only */
#endif
    for(size_t i=0;i<qn;i++)if(!vp_validate(&quads[i],clips,cn))return false;
    size_t count=(size_t)w*h;
    UiCpuPixel *linear=calloc(count,sizeof(*linear));
    if(!linear)return false;
    for(size_t i=0;i<qn;i++){
        const QuadInst *q=&quads[i];
        UiCpuRect c=vp_rect((q->flags&UI_FLAG_CLIP_INDEX)?clips[q->flags>>16].rect:q->clip);
        UiCpuPixel ink={ui_cpu_byte((float)q->fill[0]),ui_cpu_byte((float)q->fill[1]),ui_cpu_byte((float)q->fill[2]),255};
        ui_cpu_fill_span(linear,w,ui_cpu_opaque_span(w,h,vp_rect(q->rect),c,scale,0),ink);
    }
    for(size_t i=0;i<count;i++)dst[i]=vp_xrgb(linear[i]);
    free(linear);
    return true;
}
/* Same synthetic QuadInst packet and independent scalar full-buffer oracle
 * used by the actual owned wl_shm fixture and portable source test. */
static inline bool vp_fixture(uint32_t *dst,size_t bytes,int w,int h,bool alternate){
    if(!dst||w<8||h<8||w>VEIN125_CPU_DIM||h>VEIN125_CPU_DIM||bytes!=(size_t)w*h*4)return false;
    QuadInst q[3]={0};
    q[0]=(QuadInst){.rect={0,0,(float)w,(float)h},.fill={0,0,0,1}};
    q[1]=(QuadInst){.rect={1,1,(float)(w-2),(float)(h-2)},.flags=UI_FLAG_CLIP_INDEX,.fill={1,0,0,1}};
    q[2]=(QuadInst){.rect={(float)(w/2),2,(float)(w-w/2-1),(float)(h-4)},.fill={0,alternate?0:1,alternate?1:0,1}};
    ClipRect clip={.rect={2,2,(float)(w-4),(float)(h-4)}};
    for(size_t i=0;i<bytes/4;i++)dst[i]=0xa5a5a5a5u;
    q[2].flags=1u; /* unsupported feature in the last quad: entire packet refused */
    if(vp_render(dst,bytes,w,h,1,q,3,&clip,1))return false;
    for(size_t i=0;i<bytes/4;i++)if(dst[i]!=0xa5a5a5a5u)return false;
    q[2].flags=0;
    if(!vp_render(dst,bytes,w,h,1,q,3,&clip,1))return false;
    for(int y=0;y<h;y++)for(int x=0;x<w;x++){
        uint32_t expected=0xff000000u;
        if(x>=2&&x<w-2&&y>=2&&y<h-2)expected=0xffff0000u;
        if(x>=w/2&&x<w-1&&y>=2&&y<h-2)expected=alternate?0xff0000ffu:0xff00ff00u;
        if(dst[(size_t)y*w+x]!=expected)return false;
    }
    return true;
}
#endif
