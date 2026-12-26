/* Independent Windows strict text proof using the native shared DWrite atlas.
 * No HWND, GPU, clipboard or system changes. */
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "ui_win.h"
#include "../../pkg/ui/ui_clips.h"
/* White-box residency checks against the actual staged CPU renderer.
 * Link this translation unit instead of a second copy of cpu_win.c. */
#include "../../pkg/ui/win/cpu_win.c"

enum { W=320, H=96, WORDS=W*H };
static TextRun run(const char *s,uint32_t face,float width) {
    TextRun a={0};
    a.rect=(blood_f32x4){8,8,width,24};
    a.rgba[0]=255; a.rgba[1]=255; a.rgba[2]=255; a.rgba[3]=255;
    a.size_milli=16u*16u;
    a.face=face;
    a.byte_len=(uint32_t)strlen(s);
    return a;
}
static UiCpuResult paint(UiCpu *c,const char *s,TextRun a) {
    return ui_cpu_submit(c,false,NULL,0,&a,1,(const uint8_t*)s,strlen(s),NULL,0,NULL,0,0,0,0);
}
static void read_pixels(UiCpu *c,uint32_t *p) {
    assert(!c->offscreen.pixels && c->offscreen.dib);
    assert(ui_cpu_read_pixels(c,(uint8_t*)p,WORDS*4u)==WORDS*4u);
}
static uint32_t ink_pixels(const uint32_t *p) {
    uint32_t count=0;
    for(unsigned i=0;i<WORDS;i++) if(p[i]!=p[WORDS-1]) count++;
    return count;
}
static void positive(UiCpu *c,const char *s,uint32_t face,float width,const char *label) {
    TextRun a=run(s,face,width);
    UiCpuResult rc=paint(c,s,a);
    if(rc!=UI_CPU_PACKET_ACCEPTED){fprintf(stderr,"FAIL %s: %u\n",label,(unsigned)rc);abort();}
    uint32_t px[WORDS]; read_pixels(c,px);
    uint32_t ink=ink_pixels(px);
    printf("%s face=%u ink=%u\n",label,face,ink);
    assert(ink>0);
}
static void refused(UiCpu*c,const char*s,uint32_t face,UiCpuResult want,const uint32_t*old) {
    TextRun a=run(s,face,260);
    UiCpuResult rc=paint(c,s,a);
    if(rc!=want){fprintf(stderr,"FAIL refusal want=%u got=%u\n",(unsigned)want,(unsigned)rc);abort();}
    uint32_t px[WORDS];read_pixels(c,px);assert(!memcmp(px,old,sizeof(px)));
}
static void retained_scratch(UiCpu *c) {
    QuadInst q={0};
    q.rect=(blood_f32x4){0,0,W,H};
    q.fill=ui_f16x4(1,0,0,1);
    uint32_t px[WORDS];
    uint64_t seq=c->sequence;
    /* Every accepted frame contains only the final DIB. Fully opaque red
     * provides an independent exact BGRA oracle at every pixel. */
    for(unsigned i=0;i<3;i++) {
        assert(ui_cpu_submit(c,false,&q,1,NULL,0,NULL,0,NULL,0,NULL,0,0,0,0)==UI_CPU_PACKET_ACCEPTED);
        seq++;
        assert(c->offscreen.w==W && c->offscreen.h==H && c->sequence==seq);
        read_pixels(c,px);
        for(unsigned j=0;j<WORDS;j++)assert(px[j]==0xffff0000u);
    }
    /* An invalid packet leaves the exact accepted DIB and sequence alone. */
    uint32_t *dib=c->offscreen.dib;
    assert(ui_cpu_submit(c,false,&q,513,NULL,0,NULL,0,NULL,0,NULL,0,0,0,0)==UI_CPU_MALFORMED);
    assert(c->offscreen.dib==dib && c->sequence==seq);
    read_pixels(c,px);
    for(unsigned j=0;j<WORDS;j++)assert(px[j]==0xffff0000u);
    assert(ui_cpu_resize(c,W/2,H/2,1.0f));
    assert(!c->front.pixels && !c->front.dib && !c->offscreen.pixels && !c->offscreen.dib);
    assert(ui_cpu_read_pixels(c,(uint8_t*)px,sizeof(px))==0u);
    assert(ui_cpu_resize(c,W,H,1.0f));
    assert(ui_cpu_submit(c,false,&q,1,NULL,0,NULL,0,NULL,0,NULL,0,0,0,0)==UI_CPU_PACKET_ACCEPTED);
    assert(c->sequence==seq+1u);
    read_pixels(c,px);
    for(unsigned j=0;j<WORDS;j++)assert(px[j]==0xffff0000u);
    printf("CPU_LINEAR_SCRATCH_RELEASED bytes_per_bitmap=%zu\n",(size_t)WORDS*sizeof(Pixel));
}
int main(void) {
    assert(ui_text_test_cluster_ownership());
    puts("LTR_CLUSTER_OWNERSHIP_AND_TRUNCATION_OK");
    UiText*t=ui_text_create(1.0f);assert(t);
    UiCpu*c=ui_cpu_create(NULL,t,W,H,1.0f);assert(c);
    retained_scratch(c);
    positive(c,"Activity",0,260,"regular");
    positive(c,"Activity",1,260,"medium");
    positive(c,"PID 1024",UI_FACE_MONO,260,"mono");
    positive(c,"Memory \xe4\xb8\xad\xe6\x96\x87",0,260,"CJK/fallback");
    positive(c,"CPU \xc2\xb7 GPU \xe2\x86\x92",1,260,"middle-dot/arrow");
    positive(c,"An ordinary very long Activity process name",1,80,"ellipsis");
    uint32_t old[WORDS], px[WORDS];read_pixels(c,old);
    /* At 21pt, a wide W cannot precede the ellipsis. Compare the actual
     * retained raster against a directly emitted U+2026 in the same box. */
    assert(paint(c,"WWWWWW",run("WWWWWW",1,21))==UI_CPU_PACKET_ACCEPTED);
    read_pixels(c,old);
    assert(paint(c,"\xe2\x80\xa6",run("\xe2\x80\xa6",1,21))==UI_CPU_PACKET_ACCEPTED);
    read_pixels(c,px);assert(ink_pixels(px)>0 && !memcmp(old,px,sizeof(px)));
    puts("ELLIPSIS_ONLY_EXACT_RASTER_OK");
    TextRun spaces=run(" \xc2\xa0 ",0,260);
    assert(paint(c," \xc2\xa0 ",spaces)==UI_CPU_PACKET_ACCEPTED);
    read_pixels(c,px);assert(ink_pixels(px)==0);
    TextRun clip=run("Clip",0,260);
    clip.clip=(blood_f32x4){300,60,10,10};
    assert(paint(c,"Clip",clip)==UI_CPU_PACKET_ACCEPTED);
    read_pixels(c,px);assert(ink_pixels(px)==0);
    positive(c,"Previous accepted",0,260,"retained-frame");
    read_pixels(c,old);
    TextRun sentinel=run("Visible",0,260);
    sentinel.align|=UI_RUN_CLIP_INDEX;
    uint32_t no_clip=UI_NO_CLIP;
    memcpy(&sentinel.clip,&no_clip,sizeof(no_clip));
    assert(paint(c,"Visible",sentinel)==UI_CPU_MALFORMED);
    read_pixels(c,px);assert(!memcmp(px,old,sizeof(px)));
    sentinel.align|=UI_RUN_BANDED;
    assert(paint(c,"Visible",sentinel)==UI_CPU_PACKET_ACCEPTED);
    read_pixels(c,px);assert(ink_pixels(px)>0);
    positive(c,"Previous accepted",0,260,"retained-frame-after-sentinel");
    read_pixels(c,old);
    refused(c,"Bad face",UI_FACE_ICON,UI_CPU_UNSUPPORTED,old);
    refused(c,"\xc0\xaf",0,UI_CPU_MALFORMED,old);
    refused(c,"e\xcc\x81",0,UI_CPU_UNSUPPORTED,old);
    refused(c,"\xd7\x90",0,UI_CPU_UNSUPPORTED,old);
    refused(c,"\xf0\x9f\x98\x80",0,UI_CPU_UNSUPPORTED,old);
    refused(c,"\xe2\x80\x8d",0,UI_CPU_UNSUPPORTED,old);
    refused(c,"\xcd\xb8",0,UI_CPU_UNSUPPORTED,old);
    ui_text_test_fail_raster(t,2);
    refused(c,"Failed second glyph",1,UI_CPU_UNSUPPORTED,old);
    positive(c,"Fresh recovery",1,260,"fresh-recovery");
    ui_cpu_destroy(c);
    // Same physical dimensions at 2x: a 0.5pt effective clip can cover 1px.
    c=ui_cpu_create(NULL,t,W/2,H/2,2.0f);assert(c);
    positive(c,"Previous",0,100,"retained-2x");
    read_pixels(c,old);
    TextRun thin=run("Visible",0,100);
    thin.clip=(blood_f32x4){8,8,.5f,24};
    assert(paint(c,"Visible",thin)==UI_CPU_UNSUPPORTED);
    read_pixels(c,px);assert(!memcmp(px,old,sizeof(px)));
    thin.clip=(blood_f32x4){130,8,1,24};
    assert(paint(c,"Visible",thin)==UI_CPU_PACKET_ACCEPTED);
    read_pixels(c,px);assert(ink_pixels(px)==0);
    puts("POSITIVE_SUBPIXEL_CLIP_ATOMIC_REFUSAL_2X_OK");
    ui_cpu_destroy(c);ui_text_destroy(t);
    puts("WIN_CPU_STRICT_TEXT_OK");return 0;
}
