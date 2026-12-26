/* Owned diagnostic: existing WindowHost FFI, no second HWND implementation. */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include "../../pkg/ui/win/ui_win.h"
#define REQUIRE(c) do{if(!(c)){fprintf(stderr,"CPU_SHELL_FAIL %d %s\n",__LINE__,#c);goto done;}}while(0)
static uint64_t submit(uint64_t host,QuadInst*q,TextRun*r,const uint8_t*t,uint64_t flags){
    return blood_ui_present_frame(host,q,1,NULL,0,NULL,0,r,r?1:0,t,r?2:0,NULL,0,NULL,0,NULL,0,flags,0);
}
int main(int argc,char **argv){
    bool visible=argc==2&&strcmp(argv[1],"--confirm-owned-window")==0;
    if(argc!=1&&!visible)return 2;
    if(!SetEnvironmentVariableW(L"BLOOD_UI_CPU_TRACER",L"1"))return 2;
    uint64_t host=0;uint8_t *before=NULL,*after=NULL;int rc=1;
    const uint8_t title[]="Vein CPU existing WinShell diagnostic",text[]="AB";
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
    q.radii=ui_f16x4(2,2,2,2);
    REQUIRE(!submit(host,&q,&r,text,UI_PRESENT_OFFSCREEN));
    REQUIRE(ui_win_cpu_host_status(host)==UI_CPU_UNSUPPORTED);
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
