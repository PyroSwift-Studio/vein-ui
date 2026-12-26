/* Owned diagnostic: existing WindowHost FFI, no second HWND implementation. */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include "../../pkg/ui/win/ui_win.h"
#include "../../pkg/ui/ui_clips.h"
#define REQUIRE(c) do{if(!(c)){fprintf(stderr,"CPU_SHELL_FAIL %d %s\n",__LINE__,#c);goto done;}}while(0)
static uint64_t submit(uint64_t host,QuadInst*q,TextRun*r,const uint8_t*t,uint64_t flags){
    return blood_ui_present_frame(host,q,1,NULL,0,NULL,0,r,r?1:0,t,r?2:0,NULL,0,NULL,0,NULL,0,flags,0);
}
static uint64_t render_quad(UiGpu*g,QuadInst*q,ClipRect*c){
    return ui_gpu_render(g,q,1,NULL,0,NULL,0,NULL,0,NULL,0,NULL,0,c,1,0,UI_PRESENT_OFFSCREEN);
}
static unsigned channel(const uint8_t*p,unsigned w,unsigned x,unsigned y,unsigned c){return p[((size_t)y*w+x)*4+c];}
static bool eqpixel(const uint8_t*p,unsigned w,unsigned x,unsigned y,unsigned ox,unsigned oy){return !memcmp(p+((size_t)y*w+x)*4,p+((size_t)oy*w+ox)*4,4);}
static unsigned srgb_expected(float x){
    float v=x<=.0031308f?12.92f*x:1.055f*powf(x,1.f/2.4f)-.055f;
    return (unsigned)lroundf(v*255);
}
static bool close_channel(unsigned a,unsigned b){return a>b?a-b<=3:b-a<=3;}
static bool rounded_tests(unsigned scale){
    UiWinSurface surface={.kind=UI_WIN_SURFACE_CPU};
    UiGpu*g=ui_gpu_create(&surface,40,40,(float)scale);
    unsigned w=40*scale;size_t n=(size_t)w*w*4;
    uint8_t*buf=malloc(n),*saved=malloc(n);
    bool ok=false;
#define CHECK(c) do{if(!(c)){fprintf(stderr,"ROUNDED_FAIL scale=%u line=%d %s\n",scale,__LINE__,#c);goto done_quad;}}while(0)
    CHECK(g&&buf&&saved&&ui_gpu_is_cpu(g)&&!ui_gpu_is_warp(g));
    CHECK(ui_gpu_read_pixels(g,NULL,0)==((uint64_t)w<<32|w));
    QuadInst q={.rect={4.25f,4,24,24},.flags=UI_FLAG_CLIP_INDEX,.fill=ui_f16x4(1,0,0,1),
        .radii=ui_f16x4(6,6,6,6),.border=ui_f16x4(2,0,0,0),.second_ink=ui_f16x4(0,0,1,1)};
    ClipRect c={.rect={4,4,20,24}};
    CHECK(render_quad(g,&q,&c)>0&&ui_gpu_cpu_status(g)==UI_CPU_PACKET_ACCEPTED);
    CHECK(ui_gpu_read_pixels(g,buf,n)==n);
    CHECK(channel(buf,w,16*scale,16*scale,2)==255&&channel(buf,w,16*scale,16*scale,0)==0);
    CHECK(eqpixel(buf,w,4*scale,4*scale,0,0)&&eqpixel(buf,w,25*scale,16*scale,0,0));
    // Outer edge at x=4.25: pixel centers are 4.5 (1x) and 4.25 (2x).
    float cov=scale==1?.75f:.50f;
    unsigned edge=channel(buf,w,(unsigned)floorf(4.25f*scale),16*scale,0);
    CHECK(close_channel(edge,srgb_expected(cov+(2.f/255)*(1-cov))));
    // Shader's all-zero indexed clip is no clip, not an empty rectangle.
    c.rect=(blood_f32x4){0,0,0,0};CHECK(render_quad(g,&q,&c)>0&&ui_gpu_read_pixels(g,buf,n)==n);
    CHECK(!eqpixel(buf,w,25*scale,16*scale,0,0));
    // Unequal per-corner radii preserve a square top-right, round top-left.
    q.radii=ui_f16x4(6,0,0,0);CHECK(render_quad(g,&q,&c)>0&&ui_gpu_read_pixels(g,buf,n)==n);
    CHECK(eqpixel(buf,w,4*scale,4*scale,0,0)&&!eqpixel(buf,w,27*scale,4*scale,0,0));
    // Optional squircle follows the same shader exponent and increases corner coverage.
    q.radii=ui_f16x4(6,6,6,6);CHECK(render_quad(g,&q,&c)>0&&ui_gpu_read_pixels(g,buf,n)==n);
    unsigned circle=channel(buf,w,6*scale,5*scale,0);q.flags|=1u;
    CHECK(render_quad(g,&q,&c)>0&&ui_gpu_read_pixels(g,buf,n)==n);
    unsigned squircle=channel(buf,w,6*scale,5*scale,0);CHECK(squircle>circle);
    // Premultiplied translucent ring and fill partition, not double AA/composite.
    q.flags=UI_FLAG_CLIP_INDEX;q.fill=ui_f16x4(.5f,0,0,.5f);q.second_ink=ui_f16x4(0,0,.5f,.5f);
    CHECK(render_quad(g,&q,&c)>0&&ui_gpu_read_pixels(g,buf,n)==n);
    unsigned bx=5*scale,by=16*scale;
    CHECK(close_channel(channel(buf,w,bx,by,0),srgb_expected(.5f+(2.f/255)*.25f)));
    CHECK(close_channel(channel(buf,w,bx,by,2),srgb_expected(.25f+(2.f/255)*.25f)));
    memcpy(saved,buf,n);
    q.radii=ui_f16x4(-1,6,6,6);CHECK(!render_quad(g,&q,&c)&&ui_gpu_cpu_status(g)==UI_CPU_MALFORMED);
    CHECK(ui_gpu_read_pixels(g,buf,n)==n&&!memcmp(buf,saved,n));
    q.radii=ui_f16x4(NAN,6,6,6);CHECK(!render_quad(g,&q,&c)&&ui_gpu_cpu_status(g)==UI_CPU_MALFORMED);
    CHECK(ui_gpu_read_pixels(g,buf,n)==n&&!memcmp(buf,saved,n));
    q.radii=ui_f16x4(6,6,6,6);q.flags|=16u;CHECK(!render_quad(g,&q,&c)&&ui_gpu_cpu_status(g)==UI_CPU_UNSUPPORTED);
    CHECK(ui_gpu_read_pixels(g,buf,n)==n&&!memcmp(buf,saved,n));
    q.flags=UI_FLAG_CLIP_INDEX;c.rect=(blood_f32x4){0,0,0,0};
    StrokeInst line={.ctrl={4,12,10,12},.end_w={16,12,1,12},.arc=ui_f16x4(0,1,0,0),.ink=ui_f16x4(1,1,1,1),.meta={0,255,1,0}};
    CHECK(!ui_gpu_render(g,&q,1,NULL,0,NULL,0,NULL,0,&line,1,NULL,0,&c,1,0,UI_PRESENT_OFFSCREEN)&&ui_gpu_cpu_status(g)==UI_CPU_UNSUPPORTED);
    CHECK(ui_gpu_read_pixels(g,buf,n)==n&&!memcmp(buf,saved,n));
    fprintf(stderr,"CPU_ROUNDED_OK scale=%u edge=%u circle=%u squircle=%u indexed_clip=1 corners=1 premul=1 atomic_invalid=1 stroke_zero_clip_refused=1\n",scale,edge,circle,squircle);
    ok=true;
done_quad:
    if(g)ui_gpu_destroy(g);free(buf);free(saved);return ok;
#undef CHECK
}
static bool fast_quad_equivalence(unsigned scale){
    UiWinSurface surface={.kind=UI_WIN_SURFACE_CPU};
    UiGpu*g=ui_gpu_create(&surface,40,40,(float)scale);
    unsigned w=40*scale;size_t n=(size_t)w*w*4;
    uint8_t*reference=malloc(n),*fast=malloc(n);bool ok=false;
    if(!g||!reference||!fast)goto eqdone;
    for(unsigned frame=0;frame<32;frame++){
        float offset=(float)(frame%8)*.125f;
        QuadInst q[6]={0};
        q[0]=(QuadInst){.rect={0,0,40,40},.fill=ui_f16x4(.1f,.2f,.3f,1)};
        q[1]=(QuadInst){.rect={-4+offset,6.5f,31.75f,16.5f},.flags=UI_FLAG_CLIP_INDEX|1u<<16,.fill=ui_f16x4(1,0,0,1)};
        q[2]=(QuadInst){.rect={5.25f,4+offset,28,30},.radii=ui_f16x4(6,4,3,7),.border=ui_f16x4(2.5f,0,0,0),
            .flags=1u|(2u<<UI_FLAG_DRAW_BAND_SHIFT),.fill=ui_f16x4(0,0,1,1),.second_ink=ui_f16x4(.5f,0,0,.5f)};
        q[3]=(QuadInst){.rect={9,12+offset,18,20},.radii=ui_f16x4(4,6,2,5),.border=ui_f16x4(1,0,0,0),
            .flags=UI_FLAG_OVERLAY,.fill=ui_f16x4(0,.5f,0,.5f),.second_ink=ui_f16x4(1,1,1,1)};
        q[4]=(QuadInst){.rect={14.5f,0,1.25f+offset,40},.fill=ui_f16x4(1,1,0,1),.flags=UI_FLAG_OVERLAY|3u<<UI_FLAG_DRAW_BAND_SHIFT};
        q[5]=(QuadInst){.rect={24+offset,23,17,18},.fill=ui_f16x4(1,0,1,1),.border=ui_f16x4(1.5f,0,0,0),
            .second_ink=ui_f16x4(0,1,1,1),.flags=UI_FLAG_CLIP_INDEX|UI_FLAG_OVERLAY|2u<<UI_FLAG_DRAW_BAND_SHIFT};
        ClipRect clips[2]={{0},{.rect={1.25f+offset,4.5f,27.5f,24.25f}}};
        ui_cpu_test_set_fast_quads(false);
        if(!ui_gpu_render(g,q,6,NULL,0,NULL,0,NULL,0,NULL,0,NULL,0,clips,2,0,UI_PRESENT_OFFSCREEN)||ui_gpu_read_pixels(g,reference,n)!=n)goto eqdone;
        ui_cpu_test_set_fast_quads(true);
        if(!ui_gpu_render(g,q,6,NULL,0,NULL,0,NULL,0,NULL,0,NULL,0,clips,2,0,UI_PRESENT_OFFSCREEN)||ui_gpu_read_pixels(g,fast,n)!=n)goto eqdone;
        if(memcmp(reference,fast,n)){fprintf(stderr,"CPU_FAST_QUAD_DIFF scale=%u frame=%u\n",scale,frame);goto eqdone;}
    }
    fprintf(stderr,"CPU_FAST_QUAD_EQ scale=%u frames=32 bytes=%llu\n",scale,(unsigned long long)(n*32));ok=true;
eqdone:
    ui_cpu_test_set_fast_quads(true);if(g)ui_gpu_destroy(g);free(reference);free(fast);return ok;
}
int main(int argc,char **argv){
    bool visible=argc==2&&strcmp(argv[1],"--confirm-owned-window")==0;
    if(argc!=1&&!visible)return 2;
    if(!SetEnvironmentVariableW(L"BLOOD_UI_CPU_TRACER",L"1"))return 2;
    uint64_t host=0;uint8_t *before=NULL,*after=NULL;int rc=1;
    const uint8_t title[]="Vein CPU existing WinShell diagnostic",text[]="AB";
    REQUIRE(rounded_tests(1)&&rounded_tests(2));
    REQUIRE(fast_quad_equivalence(1)&&fast_quad_equivalence(2));
    REQUIRE(!(blood_ui_capabilities()&(UI_CAP_TRIS|UI_CAP_EXTERNAL_TEX|UI_CAP_HOTKEYS|UI_CAP_A11Y|UI_CAP_IME)));
    host=blood_ui_open(320,200,title,sizeof(title)-1,visible?UI_WINDOW_STANDARD:UI_WINDOW_HEADLESS_DAEMON|UI_WINDOW_SCALE_1X);
    REQUIRE(host);
    REQUIRE(ui_win_cpu_host_status(host)!=UI_CPU_NOT_SELECTED);
    REQUIRE(ui_win_a11y_root_for_host(host)==NULL);
    REQUIRE(ui_win_cpu_test_ingress(host));
    REQUIRE(!blood_ui_post_event(host,UI_EV_A11Y_ACTION,1,7,0));
    REQUIRE(!blood_ui_post_event(host,UI_EV_COMMIT,0,1,'A'));
    REQUIRE(!blood_ui_post_event(host,UI_EV_PREEDIT,0,1,0));
    REQUIRE(!blood_ui_post_event(host,0x100000001ull,0,0,0));
    REQUIRE(blood_ui_post_event(host,1,0,0,0));
    HostEvent ingress[256];uint64_t ingress_n=blood_ui_poll(host,0,ingress,256);
    bool tick=false;for(uint64_t i=0;i<ingress_n;i++){REQUIRE(ingress[i].kind==1||ingress[i].kind==2||ingress[i].kind==10);if(ingress[i].kind==1)tick=true;}
    REQUIRE(tick);
    UiImeCursor cursor={.active=1};uint8_t payload[]={0x5a,0x5a};
    REQUIRE(!blood_ui_set_ime_cursor(host,&cursor,1));
    REQUIRE(!blood_ui_ime_preedit(host,payload,2)&&!blood_ui_ime_commit(host,payload,2)&&payload[0]==0x5a&&payload[1]==0x5a);
    QuadInst q={.rect={0,0,160,100},.fill=ui_f16x4(0,0,1,1)};
    TextRun r={.rect={20,20,100,25},.byte_len=2,.size_milli=16*14,.rgba={255,255,255,255}};
    REQUIRE(submit(host,&q,&r,text,UI_PRESENT_OFFSCREEN)>0);
    REQUIRE(ui_win_cpu_host_status(host)==UI_CPU_PACKET_ACCEPTED);
    uint64_t dims=blood_ui_read_pixels(host,NULL,0),n=(dims>>32)*(dims&0xffffffffu)*4;
    REQUIRE(n&&n<67108864);
    before=malloc((size_t)n);after=malloc((size_t)n);REQUIRE(before&&after);
    REQUIRE(blood_ui_read_pixels(host,before,n)==n);
    REQUIRE(before[0]==255&&before[1]==0&&before[2]==0&&before[3]==255);
    REQUIRE(blood_ui_gpu_fence(host,0)==0);
    r.face=7;REQUIRE(!submit(host,&q,&r,text,UI_PRESENT_OFFSCREEN));
    REQUIRE(ui_win_cpu_host_status(host)==UI_CPU_UNSUPPORTED);
    REQUIRE(blood_ui_read_pixels(host,after,n)==n&&!memcmp(before,after,(size_t)n));r.face=0;
    ui_win_cpu_test_fail_raster(host,2);q.fill=ui_f16x4(1,0,0,1);
    REQUIRE(!submit(host,&q,&r,text,UI_PRESENT_OFFSCREEN));
    REQUIRE(ui_win_cpu_host_status(host)==UI_CPU_UNSUPPORTED);
    REQUIRE(blood_ui_read_pixels(host,after,n)==n&&!memcmp(before,after,(size_t)n));
    REQUIRE(submit(host,&q,&r,text,UI_PRESENT_OFFSCREEN)>0);
    REQUIRE(blood_ui_read_pixels(host,after,n)==n&&memcmp(before,after,(size_t)n)!=0);
    q.radii=ui_f16x4(-1,2,2,2);
    REQUIRE(!submit(host,&q,&r,text,UI_PRESENT_OFFSCREEN));
    REQUIRE(ui_win_cpu_host_status(host)==UI_CPU_MALFORMED);
    q.radii=ui_f16x4(0,0,0,0);
    if(visible){
        HWND h=(HWND)ui_win_hwnd_for_host(host);REQUIRE(h&&IsWindow(h));
        REQUIRE(submit(host,&q,&r,text,0)>0);
        REQUIRE(ui_win_cpu_host_status(host)==UI_CPU_PACKET_ACCEPTED);
        HostEvent ev[256];for(int i=0;i<10&&ui_win_cpu_host_status(host)!=UI_CPU_PAINT_ACCEPTED;i++)(void)blood_ui_poll(host,20,ev,256);
        REQUIRE(ui_win_cpu_host_status(host)==UI_CPU_PAINT_ACCEPTED&&ui_win_cpu_host_paints(host)>0);
        PostMessageW(h,WM_IME_STARTCOMPOSITION,0,0);PostMessageW(h,WM_IME_COMPOSITION,0,0x800);PostMessageW(h,WM_IME_ENDCOMPOSITION,0,0);
        PostMessageW(h,WM_LBUTTONDOWN,MK_LBUTTON,MAKELPARAM(20,20));PostMessageW(h,WM_LBUTTONUP,0,MAKELPARAM(20,20));
        uint64_t count=blood_ui_poll(host,20,ev,256);for(uint64_t i=0;i<count;i++)REQUIRE(ev[i].kind==1||ev[i].kind==2||ev[i].kind==10);
        RECT wr;REQUIRE(GetWindowRect(h,&wr));REQUIRE(SetWindowPos(h,NULL,0,0,wr.right-wr.left+64,wr.bottom-wr.top+64,SWP_NOMOVE|SWP_NOACTIVATE|SWP_NOZORDER));
        (void)blood_ui_poll(host,20,ev,256);REQUIRE(ui_win_cpu_host_status(host)==UI_CPU_HOST_MISMATCH);
    }
    fprintf(stderr,"CPU_SHELL_OK partial_glyph_refused=1 atomic=1 fence=0 visible=%d paints=%llu no_display_authority=1 read_only_ingress=1 reserved_face_refused=1\n",visible,(unsigned long long)ui_win_cpu_host_paints(host));rc=0;
done:
    free(before);free(after);if(host)(void)blood_ui_close(host);return rc;
}
