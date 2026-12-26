// Actual existing MacShell/NSWindow and WindowHost present_frame, no separate window/tree.
#import <Cocoa/Cocoa.h>
#include "ui_abi.h"
#include <assert.h>
#include <libproc.h>
#include <sys/resource.h>
#include <time.h>
extern uint64_t blood_ui_clipboard_read(uint64_t host,uint8_t*out,uint64_t cap);

static void metric(unsigned tag){
    struct rusage r={0};struct rusage_info_v2 v={0};struct proc_taskinfo t={0};struct timespec ts;
    assert(clock_gettime(CLOCK_MONOTONIC,&ts)==0&&getrusage(RUSAGE_SELF,&r)==0);
    assert(proc_pid_rusage(getpid(),RUSAGE_INFO_V2,(rusage_info_t*)&v)==0);
    assert(proc_pidinfo(getpid(),PROC_PIDTASKINFO,0,&t,sizeof t)==sizeof t);
    uint64_t cpu=((uint64_t)r.ru_utime.tv_sec+r.ru_stime.tv_sec)*1000000+r.ru_utime.tv_usec+r.ru_stime.tv_usec;
    fprintf(stderr,"HOST_METRIC tag=%u ns=%llu cpu_us=%llu rss=%llu footprint=%llu\n",tag,
        (unsigned long long)ts.tv_sec*1000000000ull+ts.tv_nsec,(unsigned long long)cpu,
        (unsigned long long)t.pti_resident_size,(unsigned long long)v.ri_phys_footprint);
}
static void wait_ms(uint64_t h,unsigned ms){
    struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);
    uint64_t deadline=(uint64_t)t.tv_sec*1000000000ull+t.tv_nsec+ms*1000000ull;
    do{
        HostEvent e[32];uint64_t n=blood_ui_poll(h,50,e,32);
        for(uint64_t i=0;i<n;i++)assert(e[i].kind==1||e[i].kind==2||e[i].kind==10||e[i].kind==12||e[i].kind==13);
        clock_gettime(CLOCK_MONOTONIC,&t);
    }while((uint64_t)t.tv_sec*1000000000ull+t.tv_nsec<deadline);
}
static void get_state(uint64_t h,uint64_t out[9]){
    assert(blood_mac_cpu_raster_status(h,out,9)==9);
    fprintf(stderr,"HOST_STATE accepted=%llu refused=%llu painted=%llu gen=%llu last=%llu backing=%llux%llu no_metal=%llu installed=%llu\n",
      out[0],out[1],out[2],out[3],out[4],out[5],out[6],out[7],out[8]);
    assert(out[7]==1);
    uint64_t proof[4];assert(blood_mac_cpu_paint_status(h,proof,4)==4);
    fprintf(stderr,"PAINT frame=%llu gen=%llu accepted=%llu current_gen=%llu\n",proof[0],proof[1],proof[2],proof[3]);
}
static uint64_t submit(uint64_t h,unsigned step,bool reject){
    QuadInst q[28]={0};
    q[0].rect=(blood_f32x4){10,30,100,50};q[0].fill=(blood_f16x4){0,0,1,1};
    q[1].rect=(blood_f32x4){10,30,100,50};q[1].fill=(blood_f16x4){.5,0,0,.5};
    q[2].rect=(blood_f32x4){120,30,120,50};q[2].radii=(blood_f16x4){8,8,8,8};
    q[2].fill=(blood_f16x4){0,.25,0,1};q[2].border=(blood_f16x4){2,0,0,0};q[2].second_ink=(blood_f16x4){1,1,1,1};
    if(reject)q[2].kind=2; // unsupported glass
    for(unsigned i=0;i<25;i++){
        q[i+3].rect=(blood_f32x4){10+(i%5)*170,150+(i/5)*24,165,20};
        q[i+3].fill=(blood_f16x4){.03,.05,.1,1};
    }
    char labels[4096]={0};size_t off=0;TextRun r[78]={0};
    for(unsigned i=0;i<78;i++){
        int n=snprintf(labels+off,sizeof labels-off,"Process %u %.1f",i,(double)((i+step)%100)/10);
        assert(n>0&&off+(size_t)n<sizeof labels);
        r[i]=(TextRun){.rect={10+(i%6)*145,290+(i/6)*22,140,20},.size_milli=208,.face=0,.rgba={255,255,255,255},.byte_off=(uint32_t)off,.byte_len=(uint32_t)n,.align=0x20};
        off+=(size_t)n;
    }
    r[0].rect=(blood_f32x4){10,90,240,23};r[0].face=1;
    StrokeInst st[59]={0};
    for(unsigned i=0;i<59;i++){
        float x=10+i*15,y=615+(i*7+step)%20;
        float ex=x+15,ey=615+((i+1)*7+step)%20;
        st[i]=(StrokeInst){.ctrl={x,y,0,0},.end_w={ex,ey,1,hypotf(ex-x,ey-y)},.arc={0,1,0,0},.ink={0,1,1,1},.meta={UINT32_MAX,255,1,0}};
    }
    return blood_ui_present_frame(h,q,28,NULL,0,NULL,0,r,78,(const uint8_t*)labels,off,st,59,NULL,0,NULL,0,2,0);
}
int main(void){
    @autoreleasepool{
        assert(setenv("BLOOD_UI_MAC_CPU_RASTER","1",1)==0);
        assert((blood_ui_capabilities()&(UI_CAP_TRIS|UI_CAP_ICONS|UI_CAP_GLASS|UI_CAP_A11Y|UI_CAP_IME))==0);
        const char*title="Vein CPU backing diagnostic (read-only)";
        uint64_t h=blood_ui_open(960,680,(const uint8_t*)title,strlen(title),UI_WINDOW_STANDARD|UI_WINDOW_START_HIDDEN|UI_WINDOW_NO_KEY);
        assert(h);
        uint64_t a[9],b[9];
        get_state(h,a);assert(!a[0]&&!a[2]);
        assert(blood_ui_set_visible(h,1)==0); // refused pre-image reveal
        assert(submit(h,0,true)==0);get_state(h,b);assert(b[0]==0&&b[1]==1&&b[2]==0);
        assert(submit(h,1,false)>0);wait_ms(h,200);
        get_state(h,a);assert(a[0]==1&&a[1]==1&&a[2]>=1&&a[8]==1&&a[4]==1&&a[5]>=960&&a[6]>=680);
        NSWindow*win=(__bridge NSWindow*)blood_mac_nswindow(h);assert(win&&win.isVisible);
        NSView*surface=win.contentView.subviews.lastObject;assert(surface&&surface.layer&&surface.layer.contents&&![surface.layer isKindOfClass:NSClassFromString(@"CAMetalLayer")]);
        double sc=(double)a[5]/960.0;
        uint64_t p=blood_mac_cpu_raster_pixel(h,20*sc,40*sc);
        assert((p>>24)>=126&&(p>>24)<=130&&((p>>8)&255)>=126&&((p>>8)&255)<=130&&(p&255)==255);
        uint64_t clear=blood_mac_cpu_raster_pixel(h,950*sc,670*sc);assert(clear==0);
        uint64_t border=blood_mac_cpu_raster_pixel(h,180*sc,30*sc);
        assert((border>>24)>220&&((border>>16)&255)>220&&((border>>8)&255)>220);
        uint64_t inner=blood_mac_cpu_raster_pixel(h,180*sc,55*sc);assert((inner>>24)==0&&((inner>>16)&255)>=63&&((inner>>16)&255)<=65&&(inner&255)==255);
        unsigned ink=0;
        for(uint64_t y=90*sc;y<113*sc;y++)for(uint64_t x=10*sc;x<250*sc;x++)if((blood_mac_cpu_raster_pixel(h,x,y)&255)>10)ink++;
        assert(ink>0);fprintf(stderr,"HOST_PIXELS blend=%llx transparent=%llx border=%llx text_ink=%u\n",p,clear,border,ink);
        assert(blood_ui_measure_text(h,(const uint8_t*)"CPU",3,13,1,NULL,0)>0);
        float fm[4];assert(blood_ui_font_metrics(h,13,1,fm,4)==4);
        uint64_t ix[]={0,1,3};float offs[3];assert(blood_ui_field_offsets(h,(const uint8_t*)"CPU",3,13,1,ix,3,offs,3)==3);
        assert(!blood_ui_post_event(h,4,0,10,10));assert(!blood_ui_post_event(h,7,0,'X',0));assert(!blood_ui_post_event(h,UI_EV_A11Y_ACTION,0,1,0));
        assert(!blood_ui_a11y_update(h,NULL,0,NULL,0,NULL,0,0,0));
        uint8_t sentinel[4]={42,42,42,42};
        assert(blood_ui_clipboard_read(h,NULL,0)==0);
        assert(blood_ui_clipboard_read(h,sentinel,4)==0&&sentinel[0]==42&&sentinel[1]==42&&sentinel[2]==42&&sentinel[3]==42);
        UiMacReceiptIdentity identity={0};assert(!blood_mac_receipt_identity(h,&identity,1));assert(!blood_mac_receipt_arm(h,1,1));
        assert(!blood_ui_gpu_fence(h,0));
        assert(submit(h,2,true)==0);get_state(h,b);assert(b[0]==a[0]&&b[1]==a[1]+1&&b[8]==a[8]&&b[4]==2);
        assert(blood_mac_cpu_raster_pixel(h,20*sc,40*sc)==p);
        metric(1);wait_ms(h,2000);metric(2);get_state(h,b);assert(b[8]==a[8]&&b[2]==a[2]);
        metric(3);for(unsigned i=0;i<5;i++){assert(submit(h,i+3,false)>0);wait_ms(h,1000);}metric(4);
        get_state(h,b);assert(b[0]==6&&b[8]==6&&b[2]>=6);
        uint64_t proof[4];assert(blood_mac_cpu_paint_status(h,proof,4)==4&&proof[0]==6&&proof[1]==proof[3]);
        assert(!blood_ui_set_ui_scale(h,1250));
        blood_ui_set_logical_size(h,1000,720);wait_ms(h,100);get_state(h,a);assert(a[3]>b[3]&&a[5]==0);
        assert(submit(h,10,false)>0);wait_ms(h,200);get_state(h,b);assert(b[5]>=1000&&b[6]>=720&&b[0]==7);
        assert(blood_mac_cpu_paint_status(h,proof,4)==4&&proof[0]==7&&proof[1]==b[3]);
        assert(blood_ui_close(h)==0);assert(blood_mac_cpu_raster_status(h,a,9)==0);
        puts("MAC_CPU_HOST_OK accepted_bitmap_not_receipt read_only no_metal native_close");
    }
}
