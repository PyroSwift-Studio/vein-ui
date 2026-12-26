#include "ui_cpu_raster.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

enum { W=101,H=79 };
static UiCpuPixel actual[W*H],expected[W*H];
static uint32_t rng=0x195ea7u;
static float sample(int low,int high) {
    rng=rng*1664525u+1013904223u;
    return (float)(low+(int)(rng%(uint32_t)(high-low+1)))/16;
}

/* Scalar reference checks the original pixel-center geometry, not the
 * optimized endpoint trimming or row fill implementation. */
static void scalar(UiCpuRect rect,UiCpuRect clip,float scale,float shrink,UiCpuPixel ink) {
    const float hx=rect.w*.5f-shrink,hy=rect.h*.5f-shrink;
    const float cx=rect.x+rect.w*.5f,cy=rect.y+rect.h*.5f;
    const bool clipped=clip.x!=0||clip.y!=0||clip.w!=0||clip.h!=0;
    if(hx<=0||hy<=0||(clipped&&(clip.w<=0||clip.h<=0)))return;
    for(int y=0;y<H;y++)for(int x=0;x<W;x++){
        const float px=((float)x+.5f)/scale,py=((float)y+.5f)/scale;
        if(fabsf(px-cx)>hx||fabsf(py-cy)>hy)continue;
        if(clipped&&(px<clip.x||py<clip.y||px>clip.x+clip.w||py>clip.y+clip.h))continue;
        expected[(size_t)y*W+x]=ink;
    }
}

static void parity(float scale) {
    for(unsigned n=0;n<512;n++){
        UiCpuRect rect={sample(-640,1440),sample(-640,1120),sample(0,1600),sample(0,1280)};
        UiCpuRect clip={0};
        if(n%4)clip=(UiCpuRect){sample(-320,1280),sample(-320,1024),sample(0,1280),sample(0,1024)};
        float shrink=n%3?0:sample(0,128);
        UiCpuPixel ink={(uint8_t)n,(uint8_t)(n*3u),(uint8_t)(n*11u),255};
        assert(ui_cpu_rect_valid(rect)&&ui_cpu_rect_valid(clip));
        memset(actual,0x35,sizeof actual);memset(expected,0x35,sizeof expected);
        UiCpuFillSpan span=ui_cpu_opaque_span(W,H,rect,clip,scale,shrink);
        assert(span.x0>=0&&span.x0<=W&&span.x1>=0&&span.x1<=W);
        assert(span.y0>=0&&span.y0<=H&&span.y1>=0&&span.y1<=H);
        ui_cpu_fill_span(actual,W,span,ink);
        scalar(rect,clip,scale,shrink,ink);
        assert(memcmp(actual,expected,sizeof actual)==0);
    }
    printf("CPU_RASTER_CORE_EQ scale=%.2f frames=512 bytes=%zu\n",scale,sizeof actual*512);
}
int main(void) {
    parity(1);parity(1.25f);parity(2);
    assert(!ui_cpu_rect_valid((UiCpuRect){NAN,0,1,1}));
    assert(!ui_cpu_rect_valid((UiCpuRect){0,0,-1,1}));
    assert(!ui_cpu_rect_valid((UiCpuRect){0,0,1,INFINITY}));
    assert(!ui_cpu_rect_valid((UiCpuRect){32769,0,0,0}));
    UiCpuPixel p={0,0,255,255};
    ui_cpu_blend_linear(&p,(float[4]){.5f,0,0,.5f});
    assert(p.r==128&&p.g==0&&p.b==128&&p.a==255);
    ui_cpu_blend_linear(&p,(float[4]){0,0,0,0});
    assert(p.r==128&&p.b==128&&p.a==255);
    printf("CPU_RASTER_CORE_OK premultiplied=1 invalid_rect=1\n");
    return 0;
}
