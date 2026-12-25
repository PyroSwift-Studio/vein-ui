// Native renderer qualification only: no NSWindow, screen capture, or input service.
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "ui_abi.h"

extern uint64_t ui_metal_test_glyph_uploads(UiMetal *);
extern bool ui_metal_test_used_metallib(UiMetal *);

#define REQUIRE(x) do { if (!(x)) { fprintf(stderr, "FAIL line=%d %s\n", __LINE__, #x); exit(1); } } while (0)
enum { W = 360, H = 44, LINE_H = 24, FACE_SANS = 16, FACE_MONO = 17 };
static const char *sans = "/System/Library/Fonts/HelveticaNeue.ttc";
static const char *mono = "/System/Library/Fonts/Menlo.ttc";
static const char *neutral = "AV fi I1l 0O 012345";
static const char *mixed = "AV 中文 👩‍💻 אבג";
static const char *latin = "AV fi I1l";
static const char *rtl = "אבג";
static const char *editable = "Hi 中文 你好";
static const uint64_t mixedStops[] = {0,1,2,3,6,9,10,21,22,24,26,28};
static const uint64_t latinStops[] = {0,1,2,3,4,5,6,7,8,9};
static const uint64_t rtlStops[] = {0,2,4,6};
static const uint64_t editableStops[] = {0,1,2,3,6,9,10,13,16};

typedef struct {
    float width, metrics[4], mixed[12], latin[10], rtl[4];
} Observation;

static bool close_enough(float a, float b) { return isfinite(a) && isfinite(b) && fabsf(a-b) <= 0.05f; }
static void bind(UiMetal *m, uint32_t face, const char *path) {
    REQUIRE(ui_metal_register_face(m,face,(const uint8_t *)path,strlen(path),0));
}
static void fonts(UiMetal *m) { bind(m, FACE_SANS, sans); bind(m, FACE_MONO, mono); }

static CTFontRef reference_font(const char *path, float size) {
    CFURLRef url=CFURLCreateFromFileSystemRepresentation(NULL,(const UInt8 *)path,strlen(path),false);
    REQUIRE(url);
    CFArrayRef descriptors=CTFontManagerCreateFontDescriptorsFromURL(url);
    CFRelease(url);
    REQUIRE(descriptors && CFArrayGetCount(descriptors)>0);
    CTFontRef f=CTFontCreateWithFontDescriptor(CFArrayGetValueAtIndex(descriptors,0),size,NULL);
    CFRelease(descriptors);
    REQUIRE(f);
    return f;
}

static void print_font(CTFontRef font) {
    NSString *name=CFBridgingRelease(CTFontCopyPostScriptName(font));
    NSURL *url=CFBridgingRelease(CTFontCopyAttribute(font,kCTFontURLAttribute));
    REQUIRE(name && url.path);
    if (![url.path hasPrefix:@"/System/Library/"] && ![url.path hasPrefix:@"/Library/Apple/System/Library/"]) {
        fprintf(stderr,"BLOCKED: resolved font is not an OS system asset (%s)\n",url.lastPathComponent.UTF8String);exit(10);
    }
    printf("FONT\t%s\t%s\n",name.UTF8String,url.path.UTF8String);
}

static float advance(UiMetal *m, uint32_t face, float size, const char *text) {
    float width=ui_metal_measure_text(m,(const uint8_t *)text,strlen(text),size,face,NULL,0);
    float cached=0;
    REQUIRE(width>0 && ui_metal_measure_text_cached(m,(const uint8_t *)text,strlen(text),size,face,&cached));
    REQUIRE(close_enough(width,cached));
    return width;
}

static void offsets(UiMetal *m, uint32_t face, float size, const char *text,
                    const uint64_t *stops, size_t count, float *out) {
    REQUIRE(stops[count-1]==strlen(text));
    REQUIRE(ui_metal_field_offsets(m,(const uint8_t *)text,strlen(text),size,face,stops,count,out,count)==count);
    float width=advance(m,face,size,text);
    for (size_t i=0;i<count;i++) REQUIRE(isfinite(out[i]) && out[i]>=-0.05f && out[i]<=width+0.05f);
}

static Observation observe(UiMetal *m,uint32_t face,float size,const char *path,bool report) {
    Observation o={0};
    CTFontRef ref=reference_font(path,size);
    NSAttributedString *a=[[NSAttributedString alloc] initWithString:[NSString stringWithUTF8String:mixed]
        attributes:@{(__bridge NSString *)kCTFontAttributeName:(__bridge id)ref}];
    CTLineRef line=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)a);
    REQUIRE(line);
    o.width=advance(m,face,size,mixed);
    REQUIRE(close_enough(o.width,(float)CTLineGetTypographicBounds(line,NULL,NULL,NULL)));
    REQUIRE(ui_metal_font_metrics(m,size,face,o.metrics));
    const float expected[]={CTFontGetAscent(ref),CTFontGetDescent(ref),CTFontGetLeading(ref),CTFontGetCapHeight(ref)};
    for(size_t i=0;i<4;i++) REQUIRE(close_enough(o.metrics[i],expected[i]));
    offsets(m,face,size,mixed,mixedStops,12,o.mixed);
    offsets(m,face,size,latin,latinStops,10,o.latin);
    offsets(m,face,size,rtl,rtlStops,4,o.rtl);
    REQUIRE(close_enough(o.latin[0],0) && close_enough(o.latin[9],advance(m,face,size,latin)));
    for(size_t i=1;i<10;i++) REQUIRE(o.latin[i]>=o.latin[i-1]);
    REQUIRE(close_enough(o.rtl[3],0) && close_enough(o.rtl[0],advance(m,face,size,rtl)));
    // Both CJK clusters and the combined emoji are complete nonzero advances.
    REQUIRE(o.mixed[4]>o.mixed[3] && o.mixed[5]>o.mixed[4] && o.mixed[7]>o.mixed[6]);
    for(size_t i=1;i<4;i++) REQUIRE(o.rtl[i]<=o.rtl[i-1]);
    if(report) {
        print_font(ref);
        CFArrayRef runs=CTLineGetGlyphRuns(line);
        for(CFIndex i=0;i<CFArrayGetCount(runs);i++) {
            CTRunRef run=(CTRunRef)CFArrayGetValueAtIndex(runs,i);
            CTFontRef used=(CTFontRef)CFDictionaryGetValue(CTRunGetAttributes(run),kCTFontAttributeName);
            REQUIRE(used && CTRunGetGlyphCount(run)>0);
            print_font(used);
        }
        printf("METRIC face=%u pt=%.0f advance=%.5f ascent=%.5f descent=%.5f leading=%.5f cap=%.5f latin_end=%.5f rtl_start=%.5f mixed_stops=12\n",
               face,size,o.width,o.metrics[0],o.metrics[1],o.metrics[2],o.metrics[3],o.latin[9],o.rtl[0]);
        printf("CARET face=%u pt=%.0f mixed_pts=",face,size);
        for(size_t i=0;i<12;i++)printf("%s%.5f",i?",":"",o.mixed[i]);
        printf(" rtl_pts=%.5f,%.5f,%.5f,%.5f\n",o.rtl[0],o.rtl[1],o.rtl[2],o.rtl[3]);
    }
    CFRelease(line);
    CFRelease(ref);
    return o;
}

static void same_metrics(Observation a,Observation b) {
    REQUIRE(close_enough(a.width,b.width));
    for(size_t i=0;i<4;i++) REQUIRE(close_enough(a.metrics[i],b.metrics[i]) && close_enough(a.rtl[i],b.rtl[i]));
    for(size_t i=0;i<12;i++) REQUIRE(close_enough(a.mixed[i],b.mixed[i]));
    for(size_t i=0;i<10;i++) REQUIRE(close_enough(a.latin[i],b.latin[i]));
}

typedef struct { uint8_t *bytes; uint32_t w,h; size_t n; } Pixels;
static Pixels pixels(float scale) {
    uint32_t w=(uint32_t)lroundf(W*scale),h=(uint32_t)lroundf(H*scale);
    size_t n=(size_t)w*h*4;
    uint8_t *p=calloc(n,1); REQUIRE(p);
    return (Pixels){p,w,h,n};
}

static void draw_at(UiMetal *m, Pixels p, uint32_t face, unsigned pt, const char *text,
                 float phase, float shift, unsigned mode) {
    // Modes: transparent white, opaque black/white ink, half-black/white ink, opaque white/black ink, transparent black ink.
    TextRun t={0};
    t.rect=(blood_f32x4){8+phase,4,W-16.0f,LINE_H};t.shift=(blood_f32x2){shift,0};
    t.byte_len=(uint32_t)strlen(text);t.size_milli=(uint16_t)(16*pt);t.face=(uint8_t)face;
    memset(t.rgba,255,4);if(mode==3||mode==4)memset(t.rgba,0,3);
    QuadInst bg={0};bg.rect=(blood_f32x4){0,0,W,H};
    bg.fill=(blood_f16x4){mode==3?1:0,mode==3?1:0,mode==3?1:0,mode==2?0.5f:1};
    bool background=mode>0&&mode<4;
    REQUIRE(ui_metal_render_frame(m,background?&bg:NULL,background?1:0,NULL,0,NULL,0,&t,1,
        (const uint8_t *)text,strlen(text),NULL,0,NULL,0,NULL,0,0,
        UI_METAL_FRAME_OFFSCREEN|UI_METAL_FRAME_NO_GLYPH_BUDGET)>0);
    REQUIRE(ui_metal_read_pixels(m,NULL,0)==(((uint64_t)p.w<<32)|p.h));
    REQUIRE(ui_metal_read_pixels(m,p.bytes,p.n)==p.n);
}

static void draw(UiMetal *m, Pixels p, uint32_t face, unsigned pt, const char *text,float phase,unsigned mode) {
    draw_at(m,p,face,pt,text,phase,0,mode);
}

// Native shader compensates glyph weight for light/dark polarity; compare
// each ink to its own coverage on the transparent target. sRGB encoding a
// linear white backdrop with black ink is independent of the renderer's AA.
static double srgb(double x) { return x<=0.0031308 ? 12.92*x : 1.055*pow(x,1.0/2.4)-0.055; }
static void compositing(Pixels mask, Pixels black, Pixels half, Pixels light, Pixels darkMask, unsigned *partial, unsigned *ink) {
    *partial=0;*ink=0;
    for(size_t i=0;i<mask.n;i+=4) {
        uint8_t *a=mask.bytes+i,*b=black.bytes+i,*h=half.bytes+i,*l=light.bytes+i,*d=darkMask.bytes+i;
        for(size_t j=0;j<2;j++) REQUIRE(abs((int)a[j]-a[j+1])<=1 && abs((int)b[j]-b[j+1])<=1 &&
                                        abs((int)h[j]-h[j+1])<=1 && abs((int)l[j]-l[j+1])<=1);
        REQUIRE(b[3]==255 && l[3]==255);
        REQUIRE(abs((int)h[3]-(128+(int)lround((double)a[3]*127/255)))<=2);
        REQUIRE(abs((int)a[0]-b[0])<=2 && abs((int)a[0]-h[0])<=2);
        if(a[3]>0)*ink+=1;
        if(a[3]>0 && a[3]<255)*partial+=1;
        REQUIRE(d[0]==0&&d[1]==0&&d[2]==0);
        // Allow alpha readback quantization (±0.5/255) plus two sRGB codes.
        double lo=255*srgb(fmax(0,1-((double)d[3]+0.5)/255));
        double hi=255*srgb(fmin(1,1-((double)d[3]-0.5)/255));
        REQUIRE(l[0]>=lo-2 && l[0]<=hi+2);
    }
    REQUIRE(*partial>10 && *ink>40);
    REQUIRE(mask.bytes[3]==0 && half.bytes[3]>=127 && half.bytes[3]<=129);
}

// Compare actual nonzero mask extents with CoreText glyph path bounds
// placed at the declared line baseline. Permit three physical pixels for
// glyph grid-fit, AA outer edges, and the existing rounded baseline.
static void ink_geometry(Pixels p,float scale,const char *path,float pt,Observation o) {
    uint32_t x0=p.w,y0=p.h,x1=0,y1=0;
    for(uint32_t y=0;y<p.h;y++)for(uint32_t x=0;x<p.w;x++){
        if(p.bytes[((size_t)y*p.w+x)*4+3]==0)continue;
        if(x<x0)x0=x;if(y<y0)y0=y;if(x+1>x1)x1=x+1;if(y+1>y1)y1=y+1;
    }
    REQUIRE(x0<x1&&y0<y1);
    CTFontRef ref=reference_font(path,pt);
    NSAttributedString *a=[[NSAttributedString alloc] initWithString:[NSString stringWithUTF8String:neutral]
        attributes:@{(__bridge NSString *)kCTFontAttributeName:(__bridge id)ref}];
    CTLineRef line=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)a);
    REQUIRE(line);
    CGRect ink=CTLineGetBoundsWithOptions(line,kCTLineBoundsUseGlyphPathBounds);
    float baseline=4+(LINE_H+o.metrics[0]-o.metrics[1])*0.5f;
    double expected[]={scale*(8+CGRectGetMinX(ink)),scale*(baseline-CGRectGetMaxY(ink)),
                       scale*(8+CGRectGetMaxX(ink)),scale*(baseline-CGRectGetMinY(ink))};
    double actual[]={x0,y0,x1,y1},max_error=0;
    for(size_t i=0;i<4;i++)max_error=fmax(max_error,fabs(expected[i]-actual[i]));
    printf("GEOMETRY scale=%.2f pt=%.0f baseline_pt=%.5f actual_bounds_px=%u,%u,%u,%u max_error_px=%.5f\n",
           scale,pt,baseline,x0,y0,x1,y1,max_error);
    REQUIRE(max_error<=3);
    CFRelease(line);CFRelease(ref);
}

static void verify_editable_coherence(UiMetal *m, UiMetal *fresh, float scale, Pixels p, Pixels q) {
    CTFontRef ref=reference_font(sans,14.0f);
    NSAttributedString *a=[[NSAttributedString alloc] initWithString:[NSString stringWithUTF8String:editable]
        attributes:@{(__bridge NSString *)kCTFontAttributeName:(__bridge id)ref}];
    CTLineRef line=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)a);
    REQUIRE(line);
    float adv=advance(m,FACE_SANS,14.0f,editable);
    REQUIRE(close_enough(adv,(float)CTLineGetTypographicBounds(line,NULL,NULL,NULL)));
    float pts[9]={0};
    offsets(m,FACE_SANS,14.0f,editable,editableStops,9,pts);
    REQUIRE(close_enough(pts[0],0) && close_enough(pts[8],adv));
    for(size_t i=1;i<9;i++) REQUIRE(pts[i]>pts[i-1]);

    const char *shortEdit="Hi 中文 i";
    const uint64_t shortStops[]={0,1,2,3,6,9,10,11};
    float shortPts[8]={0};
    offsets(m,FACE_SANS,14.0f,shortEdit,shortStops,8,shortPts);
    REQUIRE(pts[7]>shortPts[7]);

    const unsigned modes[]={1,2,3};
    for(size_t mi=0;mi<3;mi++) {
        unsigned mode=modes[mi];
        QuadInst quads[4]={0};
        quads[0].rect=(blood_f32x4){0,0,W,H};
        quads[0].fill=(blood_f16x4){mode==3?1:0,mode==3?1:0,mode==3?1:0,mode==2?0.5f:1};
        quads[1].rect=(blood_f32x4){8+pts[3],6,pts[5]-pts[3],20};
        quads[1].fill=(blood_f16x4){0.05f,0.25f,0.90f,1.0f};
        quads[2].rect=(blood_f32x4){8+pts[6],26,pts[8]-pts[6],2};
        quads[2].fill=(blood_f16x4){0.95f,0.70f,0.0f,1.0f};
        quads[3].rect=(blood_f32x4){8+pts[7],6,2.0f,18};
        quads[3].fill=(blood_f16x4){0.0f,0.95f,0.0f,1.0f};

        TextRun t={0};
        t.rect=(blood_f32x4){8,4,W-16.0f,LINE_H};
        t.byte_len=(uint32_t)strlen(editable);
        t.size_milli=(uint16_t)(16*14);
        t.face=FACE_SANS;
        memset(t.rgba,255,4);
        if(mode==3) memset(t.rgba,0,3);

        REQUIRE(ui_metal_render_frame(m,quads,4,NULL,0,NULL,0,&t,1,
            (const uint8_t *)editable,strlen(editable),NULL,0,NULL,0,NULL,0,0,
            UI_METAL_FRAME_OFFSCREEN|UI_METAL_FRAME_NO_GLYPH_BUDGET)>0);
        REQUIRE(ui_metal_read_pixels(m,p.bytes,p.n)==p.n);

        REQUIRE(ui_metal_render_frame(fresh,quads,4,NULL,0,NULL,0,&t,1,
            (const uint8_t *)editable,strlen(editable),NULL,0,NULL,0,NULL,0,0,
            UI_METAL_FRAME_OFFSCREEN|UI_METAL_FRAME_NO_GLYPH_BUDGET)>0);
        REQUIRE(ui_metal_read_pixels(fresh,q.bytes,q.n)==q.n);
        REQUIRE(memcmp(p.bytes,q.bytes,p.n)==0);

        uint32_t sel_y=(uint32_t)lroundf(scale*6.5f);
        uint32_t sel_x0=p.w, sel_x1=0;
        for(uint32_t x=0;x<p.w;x++) {
            uint8_t *px=p.bytes+((size_t)sel_y*p.w+x)*4;
            if(px[0] > px[1] + 40 && px[0] > px[2] + 100) { if(x<sel_x0) sel_x0=x; if(x+1>sel_x1) sel_x1=x+1; }
        }
        REQUIRE(sel_x0<sel_x1);
        REQUIRE(fabs((double)sel_x0 - scale*(8+pts[3])) <= 2.0 && fabs((double)sel_x1 - scale*(8+pts[5])) <= 2.0);

        uint32_t ul_y=(uint32_t)lroundf(scale*26.5f);
        uint32_t ul_x0=p.w, ul_x1=0;
        for(uint32_t x=0;x<p.w;x++) {
            uint8_t *px=p.bytes+((size_t)ul_y*p.w+x)*4;
            if(px[2] > px[0] + 100 && px[1] > px[0] + 80) { if(x<ul_x0) ul_x0=x; if(x+1>ul_x1) ul_x1=x+1; }
        }
        REQUIRE(ul_x0<ul_x1);
        REQUIRE(fabs((double)ul_x0 - scale*(8+pts[6])) <= 2.0 && fabs((double)ul_x1 - scale*(8+pts[8])) <= 2.0);

        uint32_t cy=(uint32_t)lroundf(scale*6.5f);
        uint32_t cx0=p.w, cx1=0;
        for(uint32_t x=0;x<p.w;x++) {
            uint8_t *px=p.bytes+((size_t)cy*p.w+x)*4;
            if(px[1] > px[2] + 100 && px[1] > px[0] + 100) { if(x<cx0) cx0=x; if(x+1>cx1) cx1=x+1; }
        }
        REQUIRE(cx0<cx1);
        REQUIRE(fabs((double)cx0 - scale*(8+pts[7])) <= 2.0 && fabs((double)cx1 - scale*(8+pts[7]+2.0f)) <= 2.0);

        printf("EDITABLE_COHERENCE scale=%.2f mode=%u adv=%.5f sel_px=%u..%u ul_px=%u..%u caret_px=%u..%u fresh_equal=1\n",
            scale,mode,adv,sel_x0,sel_x1,ul_x0,ul_x1,cx0,cx1);
    }
    CFRelease(line);
    CFRelease(ref);
}

int main(int argc,char **argv) {
    @autoreleasepool {
        REQUIRE(argc==2);setvbuf(stdout,NULL,_IOLBF,0);
        id<MTLDevice> device=MTLCreateSystemDefaultDevice();
        if(!device) { fprintf(stderr,"BLOCKED: no Metal device\n"); return 10; }
        printf("DEVICE %s; profile=R8 grayscale coverage + BGRA color glyph; RGB/subpixel-AA unsupported; no display receipt\n",device.name.UTF8String);
        UiMetal *m=ui_metal_create(NULL,W,H,1,true);
        if(!m) { fprintf(stderr,"BLOCKED: headless renderer unavailable\n");return 10; }
        fonts(m);
        Observation first[2][3];
        const float scales[]={1,1.25,2,1};
        for(size_t k=0;k<4;k++) {
            float scale=scales[k];
            ui_metal_resize(m,W,H,scale);
            UiMetal *fresh=ui_metal_create(NULL,W,H,scale,true); REQUIRE(fresh);fonts(fresh);
            uint64_t before=ui_metal_test_glyph_uploads(m);
            Pixels p=pixels(scale),q=pixels(scale),r=pixels(scale),s=pixels(scale),d=pixels(scale);
            unsigned priorInk[2]={0}, ink14[2]={0};
            for(size_t f=0;f<2;f++) for(size_t n=0;n<3;n++) {
                uint32_t face=f?FACE_MONO:FACE_SANS;unsigned pt=12+2*(unsigned)n;
                Observation observed=observe(m,face,pt,f?mono:sans,k==0);
                if(k==0)first[f][n]=observed;else same_metrics(first[f][n],observed);
                same_metrics(observed,observe(fresh,face,pt,f?mono:sans,false));
                draw(m,p,face,pt,neutral,0,0);
                draw(fresh,q,face,pt,neutral,0,0);
                REQUIRE(memcmp(p.bytes,q.bytes,p.n)==0);
                ink_geometry(p,scale,f?mono:sans,pt,observed);
                uint64_t warm=ui_metal_test_glyph_uploads(m);
                draw(m,q,face,pt,neutral,0,1);draw(m,r,face,pt,neutral,0,2);draw(m,s,face,pt,neutral,0,3);draw(m,d,face,pt,neutral,0,4);
                REQUIRE(ui_metal_test_glyph_uploads(m)==warm);
                unsigned partial,ink;compositing(p,q,r,s,d,&partial,&ink);
                REQUIRE(ink>priorInk[f]);priorInk[f]=ink;if(pt==14)ink14[f]=ink;
                draw(m,q,face,pt,mixed,0,0);
                draw(fresh,r,face,pt,mixed,0,0);
                REQUIRE(memcmp(q.bytes,r.bytes,q.n)==0);
                unsigned chroma=0;for(size_t i=0;i<q.n;i+=4)
                    if(q.bytes[i+3]>40 && (abs((int)q.bytes[i]-q.bytes[i+1])>30||abs((int)q.bytes[i+1]-q.bytes[i+2])>30))chroma++;
                REQUIRE(chroma>5);
                printf("RASTER scale=%.2f face=%u pt=%u size=%ux%u ink=%u alpha_edges=%u emoji_chroma=%u fresh_equal=1 gray_fringe=0\n",
                    scale,face,pt,p.w,p.h,ink,partial,chroma);
            }
            REQUIRE(ui_metal_test_glyph_uploads(m)>before && ink14[0]!=ink14[1]);
            // Test phase independently at fixed geometry; compare warmed phase to fresh renderer.
            draw(m,p,FACE_MONO,14,"Z",0,0);
            uint64_t originUploads=ui_metal_test_glyph_uploads(m);
            draw(m,q,FACE_MONO,14,"Z",0.25f/scale,0);
            uint64_t phaseUploads=ui_metal_test_glyph_uploads(m);
            draw(fresh,r,FACE_MONO,14,"Z",0.25f/scale,0);
            printf("PHASE scale=%.2f phase_uploads=%llu same_fresh=%d same_pixels_as_rest=%d\n",scale,
                (unsigned long long)(phaseUploads-originUploads),memcmp(q.bytes,r.bytes,q.n)==0,memcmp(p.bytes,q.bytes,p.n)==0);
            REQUIRE(memcmp(q.bytes,r.bytes,q.n)==0 && phaseUploads>originUploads);
            uint64_t warm=ui_metal_test_glyph_uploads(m);
            draw(m,r,FACE_MONO,14,"Z",0.25f/scale,0);
            REQUIRE(memcmp(q.bytes,r.bytes,q.n)==0 && ui_metal_test_glyph_uploads(m)==warm);
            draw_at(m,q,FACE_MONO,14,"Z",0,0.25f/scale,0);
            draw_at(fresh,r,FACE_MONO,14,"Z",0,0.25f/scale,0);
            REQUIRE(memcmp(q.bytes,r.bytes,q.n)==0 && memcmp(p.bytes,q.bytes,p.n)!=0);
            // Existing slot rebind must not reuse old face metrics or raster.
            float old=advance(m,FACE_SANS,14,neutral);
            bind(m,FACE_SANS,mono);
            float replacement=advance(m,FACE_SANS,14,neutral);
            REQUIRE(fabsf(old-replacement)>1 && close_enough(replacement,advance(m,FACE_MONO,14,neutral)));
            draw(m,p,FACE_SANS,14,neutral,0,0);draw(fresh,r,FACE_MONO,14,neutral,0,0);
            REQUIRE(memcmp(p.bytes,r.bytes,p.n)==0);
            bind(m,FACE_SANS,sans);
            REQUIRE(close_enough(old,advance(m,FACE_SANS,14,neutral)));
            // Record representative real frame from the renderer; no font binary is copied.
            verify_editable_coherence(m,fresh,scale,p,q);
            draw(m,p,FACE_SANS,16,mixed,0,0);
            NSString *name=[NSString stringWithFormat:@"%s/specimen-%.2f.png",argv[1],scale];
            REQUIRE(ui_metal_save_png(m,name.UTF8String));
            printf("CACHE scale=%.2f scale_atlas_regenerated=1 repeat_no_upload=1 phase_distinct=1 fractional_shift_distinct=1 face_rebound=1 updates=%llu\n",
                scale,(unsigned long long)(ui_metal_test_glyph_uploads(m)-before));
            REQUIRE(ui_metal_dropped_frames(m)==0 && ui_metal_dropped_quads(m)==0);
            ui_metal_destroy(fresh);
            free(p.bytes);free(q.bytes);free(r.bytes);free(s.bytes);free(d.bytes);
        }
        printf("METALLIB precompiled=%d\n",ui_metal_test_used_metallib(m));
        printf("PASS actual headless Metal specimens and native CoreText metrics; physical device/IME/AT BLOCKED\n");
        ui_metal_destroy(m);
        return 0;
    }
}
