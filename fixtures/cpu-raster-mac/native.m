/* Opt-in fixture only. Consumes pinned Blood packet ABI, not a widget tree.
 * 1 accepted, 2 unsupported, 3 malformed, 4 allocation failure, 5 host mismatch. */
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#include <sys/resource.h>
#include <libproc.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>

#include "../../pkg/ui/ui_clips.h"

static NSWindow *window;
static CGContextRef retained;
static NSUInteger draws;
static uint64_t now_ns(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return (uint64_t)t.tv_sec*1000000000ull+t.tv_nsec;}

@interface RasterView:NSView
@property(nonatomic,assign) CGImageRef image;
@end
@implementation RasterView
-(void)drawRect:(NSRect)dirty {
    (void)dirty;
    if(!self.image)return;
    CGContextRef c=NSGraphicsContext.currentContext.CGContext;
    CGContextDrawImage(c,NSRectToCGRect(self.bounds),self.image);
    draws++;
    NSRect backing=[self convertRectToBacking:self.bounds];
    fprintf(stderr,"CPU_RASTER_DRAW count=%lu visible=%d screen=%d backing_w=%.0f backing_h=%.0f\n",
        (unsigned long)draws,self.window.isVisible,NSGraphicsContext.currentContext.isDrawingToScreen,
        backing.size.width,backing.size.height);
}
@end
static RasterView *view;
static CGImageRef displayed;

static bool finite4(blood_f32x4 a){for(int i=0;i<4;i++)if(!isfinite(a[i]))return false;return true;}
static bool zero4(blood_f32x4 a){for(int i=0;i<4;i++)if(a[i]!=0)return false;return true;}
static bool halfzero(blood_f16x4 a){for(int i=0;i<4;i++)if(a[i]!=0)return false;return true;}
static bool rectok(blood_f32x4 r){return finite4(r)&&r[2]>=0&&r[3]>=0;}
static bool inkok(blood_f16x4 a){if(!isfinite((float)a[3])||a[3]<0||a[3]>1)return false;for(int i=0;i<3;i++)if(!isfinite((float)a[i])||a[i]<0||a[i]>a[3])return false;return true;}
static CGRect rect4(blood_f32x4 v){return CGRectMake(v[0],v[1],v[2],v[3]);}
static float to_linear(float v){return v<=0.04045f?v/12.92f:powf((v+0.055f)/1.055f,2.4f);}
static CGColorRef ink(CGColorSpaceRef space,blood_f16x4 p){
    CGFloat a=p[3];CGFloat c[4]={0,0,0,a};
    if(a>0)for(int i=0;i<3;i++)c[i]=(CGFloat)p[i]/a;
    return CGColorCreate(space,c);
}
static bool clip_ok_rect(uint32_t ix,const ClipRect *clips,uint64_t n){
    return ix==UI_NO_CLIP || (ix<n && rectok(clips[ix].rect)&&zero4(clips[ix].radii));
}
static void set_clip(CGContextRef c,blood_f32x4 r){
    if(!zero4(r))CGContextClipToRect(c,rect4(r));
}
static void clip_idx(CGContextRef c,uint32_t ix,const ClipRect* clips){
    if(ix!=UI_NO_CLIP)set_clip(c,clips[ix].rect);
}
static uint32_t runclip(const TextRun *r){uint32_t x;memcpy(&x,&r->clip,sizeof x);return x;}
static CTLineRef line(const TextRun *r,const uint8_t *text,CGColorRef color){
    CFStringRef s=CFStringCreateWithBytes(NULL,text+r->byte_off,r->byte_len,kCFStringEncodingUTF8,false);
    if(!s)return NULL;
    CTFontRef f=CTFontCreateUIFontForLanguage(kCTFontUIFontSystem,r->size_milli/16.0,NULL);
    if(!f){CFRelease(s);return NULL;}
    const void *keys[]={kCTFontAttributeName,kCTForegroundColorAttributeName};
    const void *values[]={f,color};
    CFDictionaryRef a=CFDictionaryCreate(NULL,keys,values,color?2:1,&kCFTypeDictionaryKeyCallBacks,&kCFTypeDictionaryValueCallBacks);
    CFAttributedStringRef str=a?CFAttributedStringCreate(NULL,s,a):NULL;
    CTLineRef l=str?CTLineCreateWithAttributedString(str):NULL;
    if(str)CFRelease(str);if(a)CFRelease(a);CFRelease(f);CFRelease(s);return l;
}
static bool draw_run(CGContextRef c,CGColorSpaceRef space,const TextRun*r,const uint8_t*text,const ClipRect*clips,double scale){
    CGFloat rgba[4]={to_linear(r->rgba[0]/255.f),to_linear(r->rgba[1]/255.f),to_linear(r->rgba[2]/255.f),r->rgba[3]/255.0};
    CGColorRef color=CGColorCreate(space,rgba);if(!color)return false;
    CTLineRef l=line(r,text,color);CGColorRelease(color);if(!l)return false;
    CGFloat asc=0,desc=0,leading=0;
    double tw=CTLineGetTypographicBounds(l,&asc,&desc,&leading);
    CGFloat x=r->rect[0],by=r->rect[1]+(r->rect[3]+asc-desc)*0.5;
    if((r->align&3)==1 && tw<r->rect[2])x+=(r->rect[2]-tw)*0.5;
    else if((r->align&3)==2 && tw<r->rect[2])x+=r->rect[2]-tw;
    by=round(by*scale)/scale;
    CGContextSaveGState(c);
    if(r->align&UI_RUN_CLIP_INDEX)clip_idx(c,runclip(r),clips);else set_clip(c,r->clip);
    CGContextClipToRect(c,rect4(r->rect)); // Bounded single-line run only, no wrap/truncation parity claimed.
    CGContextTranslateCTM(c,x,by);CGContextScaleCTM(c,1,-1);
    CGContextSetTextMatrix(c,CGAffineTransformIdentity);CGContextSetTextPosition(c,0,0);
    CTLineDraw(l,c);CGContextRestoreGState(c);CFRelease(l);return true;
}

uint64_t vein_cpu_open(void) {
    if(window || ![NSThread isMainThread])return 0;
    [NSApplication sharedApplication];[NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];[NSApp finishLaunching];
    window=[[NSWindow alloc] initWithContentRect:NSMakeRect(50,50,960,680)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    window.title=@"Vein retained CPU packet tracer (isolated)";
    window.ignoresMouseEvents=YES;window.releasedWhenClosed=NO;
    view=[[RasterView alloc] initWithFrame:NSMakeRect(0,0,960,680)];
    view.wantsLayer=NO;window.contentView=view;[window orderFrontRegardless];
    return 1;
}
void vein_cpu_wait(uint64_t ms){
    uint64_t deadline=now_ns()+ms*1000000ull;
    CFRunLoopRunInMode(kCFRunLoopDefaultMode,ms/1000.0,false);
    uint64_t current=now_ns();if(current<deadline){uint64_t n=deadline-current;struct timespec t={(time_t)(n/1000000000ull),(long)(n%1000000000ull)};nanosleep(&t,NULL);}
}
uint64_t vein_cpu_scale(void){return window?(uint64_t)llround(window.backingScaleFactor*1000):0;}
uint64_t vein_cpu_draws(void){return draws;}

uint64_t vein_cpu_submit(uint64_t scale,uint64_t display,
    const QuadInst*q,uint64_t qn,const TextRun*r,uint64_t rn,
    const uint8_t*text,uint64_t tn,const StrokeInst*s,uint64_t sn,
    const ClipRect*clips,uint64_t cn,uint64_t tris,uint64_t icons,uint64_t images,uint64_t glyphs) {
    if(scale!=1&&scale!=2)return 3;
    if(qn>512||rn>128||sn>512||cn>1024||tn>65536)return 3;
    if((qn&&!q)||(rn&&!r)||(sn&&!s)||(cn&&!clips)||(tn&&!text))return 3;
    if(tris||icons||images||glyphs){fprintf(stderr,"unsupported lanes tris=%llu icons=%llu images=%llu glyphs=%llu\n",tris,icons,images,glyphs);return 2;}
    if(display && (!window || vein_cpu_scale()!=scale*1000 ||
       [view convertRectToBacking:view.bounds].size.width!=960*scale ||
       [view convertRectToBacking:view.bounds].size.height!=680*scale))return 5;
    // Validate every lane before allocating/replacing/presenting ANY frame.
    for(uint64_t i=0;i<qn;i++){
        const QuadInst *a=&q[i];
        if(a->kind!=0 || !halfzero(a->radii)||!halfzero(a->border)||!halfzero(a->shadow)||
           (a->flags&~(UI_FLAG_OVERLAY|UI_FLAG_CLIP_INDEX|UI_FLAG_DRAW_BAND_MASK|0xFFFF0000u))){fprintf(stderr,"quad kind=%u flags=%u radii=%g border=%g shadow=%g\n",a->kind,a->flags,(double)a->radii[0],(double)a->border[0],(double)a->shadow[0]);return 2;}
        if(!rectok(a->rect)||!inkok(a->fill))return 3;
        if(a->flags&UI_FLAG_CLIP_INDEX){if(!clip_ok_rect(a->flags>>16,clips,cn))return 2;}
        else if((a->flags>>16)||!rectok(a->clip))return 3;
    }
    for(uint64_t i=0;i<rn;i++){
        const TextRun*a=&r[i];
        if(a->face!=0 || (a->align&UI_RUN_TRIM_CAP) || (a->align&3)==3 || a->shift[0]!=0||a->shift[1]!=0||a->loose!=0||a->fade_y!=0){fprintf(stderr,"run face=%u align=%u shift=%g,%g loose=%g fade=%g\n",a->face,a->align,(double)a->shift[0],(double)a->shift[1],(double)a->loose,(double)a->fade_y);return 2;}
        if(!a->size_milli||!rectok(a->rect)||a->byte_off>tn||a->byte_len>tn-a->byte_off)return 3;
        if(a->rect[3]>a->size_milli/16.f*2.2f)return 2;
        if((a->align&UI_RUN_BANDED)&&!(a->align&UI_RUN_CLIP_INDEX))return 3;
        if(a->align&UI_RUN_CLIP_INDEX){if(!clip_ok_rect(runclip(a),clips,cn))return 2;}
        else if(!rectok(a->clip))return 3;
        if(a->byte_len){
            if(memchr(text+a->byte_off,'\n',a->byte_len))return 2;
            CTLineRef l=line(a,text,NULL);
            if(!l)return 3;
            double width=CTLineGetTypographicBounds(l,NULL,NULL,NULL);
            CFRelease(l);
            // The GPU path ellipsizes oversized lines. Refuse, rather than silently clip.
            if(!isfinite(width)||width>a->rect[2]){
                fprintf(stderr,"unsupported text overflow width=%.3f available=%.3f\n",width,(double)a->rect[2]);
                return 2;
            }
        }
    }
    for(uint64_t i=0;i<sn;i++){
        const StrokeInst*a=&s[i];
        if(a->meta[3]!=0 || a->meta[1]!=255 || (a->meta[2]&~(1u|UI_STROKE_OVERLAY|UI_STROKE_BAND_MASK))||
            a->arc[0]!=0 || a->arc[2]!=0 || a->arc[3]!=0 ||
            a->arc[1]!=1){fprintf(stderr,"stroke meta=%u,%u,%u,%u arc=%g,%g,%g,%g length=%g\n",a->meta[0],a->meta[1],a->meta[2],a->meta[3],(double)a->arc[0],(double)a->arc[1],(double)a->arc[2],(double)a->arc[3],(double)a->end_w[3]);return 2;}
        if(!finite4(a->ctrl)||!finite4(a->end_w)||a->end_w[2]<=0||!inkok(a->ink))return 3;
        if(!clip_ok_rect(a->meta[0],clips,cn))return 2;
    }
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceLinearSRGB);
    if(!space)return 4;
    CGContextRef c=CGBitmapContextCreate(NULL,960*scale,680*scale,8,960*scale*4,space,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    if(!c){CGColorSpaceRelease(space);return 4;}
    CGContextTranslateCTM(c,0,680*scale);CGContextScaleCTM(c,scale,-(double)scale);
    CGContextClearRect(c,CGRectMake(0,0,960,680));
    // Honor Blood's base/overlay and ascending draw bands with order quad, stroke, text.
    for(unsigned layer=0;layer<2;layer++)for(unsigned band=0;band<=UI_MAX_DRAW_BAND;band++){
        for(uint64_t i=0;i<qn;i++){
            const QuadInst*a=&q[i];if(!!(a->flags&UI_FLAG_OVERLAY)!=layer||ui_draw_band(a->flags)!=band)continue;
            CGColorRef color=ink(space,a->fill);if(!color)goto failed;
            CGContextSaveGState(c);
            if(a->flags&UI_FLAG_CLIP_INDEX)clip_idx(c,a->flags>>16,clips);else set_clip(c,a->clip);
            CGContextSetFillColorWithColor(c,color);CGColorRelease(color);CGContextFillRect(c,rect4(a->rect));CGContextRestoreGState(c);
        }
        for(uint64_t i=0;i<sn;i++){
            const StrokeInst*a=&s[i];if(!!(a->meta[2]&UI_STROKE_OVERLAY)!=layer||ui_stroke_band(a)!=band)continue;
            CGColorRef color=ink(space,a->ink);if(!color)goto failed;
            CGContextSaveGState(c);clip_idx(c,a->meta[0],clips);
            CGContextSetStrokeColorWithColor(c,color);CGColorRelease(color);CGContextSetLineWidth(c,a->end_w[2]*2);
            CGContextSetLineCap(c,(a->meta[2]&1)?kCGLineCapRound:kCGLineCapButt);
            CGContextMoveToPoint(c,a->ctrl[0],a->ctrl[1]);CGContextAddLineToPoint(c,a->end_w[0],a->end_w[1]);CGContextStrokePath(c);CGContextRestoreGState(c);
        }
        for(uint64_t i=0;i<rn;i++){
            const TextRun*a=&r[i];if(!!(a->align&128)!=layer||ui_run_band(a)!=band)continue;
            if(a->byte_len&&!draw_run(c,space,a,text,clips,scale))goto failed;
        }
    }
    CGColorSpaceRelease(space);
    CGImageRef image=display?CGBitmapContextCreateImage(c):NULL;
    if(display&&!image){CGContextRelease(c);return 4;}
    if(retained)CGContextRelease(retained);retained=c;
    if(display){if(displayed)CGImageRelease(displayed);displayed=image;view.image=image;[view setNeedsDisplay:YES];[window displayIfNeeded];}
    return 1;
failed:
    CGColorSpaceRelease(space);CGContextRelease(c);return 4;
}
uint64_t vein_cpu_pixel(uint64_t x,uint64_t y){
    if(!retained || x>=CGBitmapContextGetWidth(retained)||y>=CGBitmapContextGetHeight(retained))return 0;
    const uint8_t *p=(const uint8_t*)CGBitmapContextGetData(retained)+y*CGBitmapContextGetBytesPerRow(retained)+4*x;
    return ((uint64_t)p[0]<<24)|((uint64_t)p[1]<<16)|((uint64_t)p[2]<<8)|p[3];
}
uint64_t vein_cpu_ink(uint64_t x,uint64_t y,uint64_t w,uint64_t h){
    if(!retained||x>CGBitmapContextGetWidth(retained)||w>CGBitmapContextGetWidth(retained)-x||
        y>CGBitmapContextGetHeight(retained)||h>CGBitmapContextGetHeight(retained)-y)return 0;
    uint64_t n=0;
    for(uint64_t j=y;j<y+h;j++)for(uint64_t i=x;i<x+w;i++){
        uint64_t p=vein_cpu_pixel(i,j);
        if((p>>24)>160&&((p>>16)&255)>160&&((p>>8)&255)>160)n++;
    }
    return n;
}
uint64_t vein_cpu_hash(void){
    if(!retained)return 0;
    const uint8_t*p=CGBitmapContextGetData(retained);
    uint64_t hash=1469598103934665603ull,n=CGBitmapContextGetBytesPerRow(retained)*CGBitmapContextGetHeight(retained);
    for(uint64_t i=0;i<n;i++){hash^=p[i];hash*=1099511628211ull;}
    return hash;
}
void vein_cpu_mark(uint64_t tag){
    struct rusage u={0};struct proc_taskinfo t={0};struct rusage_info_v2 r={0};
    int pid=getpid();int ok=getrusage(RUSAGE_SELF,&u)==0&&proc_pidinfo(pid,PROC_PIDTASKINFO,0,&t,sizeof t)==sizeof t&&proc_pid_rusage(pid,RUSAGE_INFO_V2,(rusage_info_t*)&r)==0;
    uint64_t cpu=((uint64_t)u.ru_utime.tv_sec+u.ru_stime.tv_sec)*1000000ull+u.ru_utime.tv_usec+u.ru_stime.tv_usec;
    fprintf(stderr,"CPU_RASTER_MARK tag=%llu ns=%llu cpu_us=%llu rss=%llu footprint=%llu valid=%d draws=%lu\n",
        (unsigned long long)tag,(unsigned long long)now_ns(),(unsigned long long)cpu,(unsigned long long)t.pti_resident_size,(unsigned long long)r.ri_phys_footprint,ok,(unsigned long)draws);
}
uint64_t vein_cpu_close(void){
    view.image=NULL;if(displayed){CGImageRelease(displayed);displayed=NULL;}
    if(retained){CGContextRelease(retained);retained=NULL;}
    [window close];window=nil;view=nil;return 1;
}
