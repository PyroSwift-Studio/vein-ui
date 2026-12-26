// Compare existing and extracted CoreText layout and CPU bitmap paint, not GPU atlas pixels.
#if defined(TEXT_ONLY)
#include "native_text_layout.h"
#else
#if defined(STOCK)
#include "metal_stock.m"
#include "stock_layout_oracle.h"
#else
#include "metal_mac.m"
#endif
#endif
#include <assert.h>
#include <stdio.h>

#if defined(TEXT_ONLY)
typedef UiNativeText Context;
static CTFontRef font_for(Context*c,uint16_t size,uint8_t face){return ui_ct_copy_font(c,size,face);}
static CFDictionaryRef attributes(CTFontRef f){
    const void*k[]={kCTFontAttributeName};const void*v[]={f};
    return CFDictionaryCreate(NULL,k,v,1,&kCFTypeDictionaryKeyCallBacks,&kCFTypeDictionaryValueCallBacks);
}
static CTLineRef line_for(CTFontRef f,const TextRun*tr,const uint8_t*bytes,double*w){
    CFStringRef s=CFStringCreateWithBytes(NULL,bytes,tr->byte_len,kCFStringEncodingUTF8,false);
    if(!s)return NULL;
    CFDictionaryRef a=attributes(f);CTLineRef line=ui_ct_line_from_string(s,a);
    if(a)CFRelease(a);CFRelease(s);if(line)*w=CTLineGetTypographicBounds(line,NULL,NULL,NULL);return line;
}
static CTLineRef truncate_for(CTFontRef f,CTLineRef line,float width,double*w){
    CFStringRef s=ui_ct_ellipsis_string();CFDictionaryRef a=s?attributes(f):NULL;
    CTLineRef t=ui_ct_copy_truncated(line,width,s,a);if(a)CFRelease(a);if(s)CFRelease(s);
    if(t)*w=CTLineGetTypographicBounds(t,NULL,NULL,NULL);return t;
}
#else
typedef UiMetal Context;
static CTFontRef font_for(Context*c,uint16_t size,uint8_t face){return copy_font(c,size,face);}
#endif

// Only the stock oracle contains a test-only copy of old inline blocks, generated from
// exact pinned source. Both renderer programs call their actual label/ellipsis paths.
static bool should_wrap(const TextRun*r,bool trim) {
#if defined(STOCK)
    float size_pt=(float)r->size_milli/16.0f;return !trim&&r->rect[3]>size_pt*2.2f;
#else
    return ui_ct_needs_wrap(r,trim);
#endif
}
static bool should_truncate(const TextRun*r,double w,bool self_clipped){
#if defined(STOCK)
    return !self_clipped&&w>r->rect[2]+1.0&&r->rect[2]>20.0;
#else
    return ui_ct_needs_truncation(r,w,self_clipped);
#endif
}
static CTFrameRef frame_for(CTFontRef f,const TextRun*r,const uint8_t*b){
#if defined(STOCK)
    return stock_frame(f,r,b,r->byte_len);
#else
    bool made=false;CTFrameRef frame=ui_ct_copy_frame(f,r,b,r->byte_len,&made);assert(made);return frame;
#endif
}
static void wrapped_origin(const TextRun*r,CTLineRef l,CGPoint o,uint8_t al,float*x,float*y){
#if defined(STOCK)
    stock_wrapped_origin(r,l,o,al,x,y);
#else
    ui_ct_wrapped_origin(r,l,o,al,x,y);
#endif
}
static void draw_origin(const TextRun*r,CTLineRef l,bool full,bool trim,uint8_t al,double w,CTFontRef f,float*x,float*y){
    float a=CTFontGetAscent(f),d=CTFontGetDescent(f),c=CTFontGetCapHeight(f);
#if defined(STOCK)
    stock_draw_origin(r,l,full,trim,al,w,a,d,c,x,y);
#else
    ui_ct_draw_origin(r,l,full,trim,al,w,a,d,c,x,y);
#endif
}
static void paint_line(CGContextRef c,CTLineRef l,float x,float y){
    // CTLineDraw consumes this very shaped line's positions, not a re-created string.
    CGContextSaveGState(c);CGContextTranslateCTM(c,x,y);CGContextScaleCTM(c,1,-1);
    CGContextSetTextMatrix(c,CGAffineTransformIdentity);CGContextSetTextPosition(c,0,0);
    CTLineDraw(l,c);CGContextRestoreGState(c);
}
static void report_line(CTLineRef l,float x,float y,unsigned scale){
    CFRange range=CTLineGetStringRange(l);
    printf("line %ld %ld %a %a %a",(long)range.location,(long)range.length,CTLineGetTypographicBounds(l,NULL,NULL,NULL),(double)x,(double)y);
    CFArrayRef runs=CTLineGetGlyphRuns(l);CFIndex nr=CFArrayGetCount(runs);
    for(CFIndex i=0;i<nr;i++){
        CTRunRef r=(CTRunRef)CFArrayGetValueAtIndex(runs,i);
        CFRange rr=CTRunGetStringRange(r);CFIndex n=CTRunGetGlyphCount(r);
        printf(" run%ld:%ld:%ld",(long)rr.location,(long)rr.length,(long)n);
        for(CFIndex j=0;j<n;j++){CGGlyph g;CGPoint p;CTRunGetGlyphs(r,CFRangeMake(j,1),&g);CTRunGetPositions(r,CFRangeMake(j,1),&p);
            printf(" %u:%a:%a",g,(double)((x+(float)p.x)*scale),(double)((y-(float)p.y)*scale));}
    }
    putchar('\n');
}
static uint64_t hash_bitmap(CGContextRef c,unsigned w,unsigned h){
    const uint8_t*p=CGBitmapContextGetData(c);uint64_t hash=14695981039346656037ull;
    uint64_t n=(uint64_t)CGBitmapContextGetBytesPerRow(c)*h,ink=0;
    for(uint64_t i=0;i<n;i++){hash^=p[i];hash*=1099511628211ull;}
    for(unsigned y=0;y<h;y++)for(unsigned x=0;x<w;x++)if(p[(uint64_t)y*CGBitmapContextGetBytesPerRow(c)+4*x+3]>0)ink++;
    printf("bitmap %ux%u hash=%016llx ink=%llu\n",w,h,(unsigned long long)hash,(unsigned long long)ink);
    return ink;
}
static void test_case(Context*c,const char*s,uint8_t face,uint8_t al,bool trim,bool scroll,float width,float height,unsigned scale,unsigned id){
    TextRun r={.rect={10.25f,8.5f,width,height},.size_milli=13*16,.face=face,.align=al,.byte_len=(uint32_t)strlen(s)};
    CTFontRef f=font_for(c,r.size_milli,r.face);assert(f);
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);assert(space);
    unsigned w=320*scale,h=180*scale;
    CGContextRef cg=CGBitmapContextCreate(NULL,w,h,8,w*4,space,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);assert(cg);CGColorSpaceRelease(space);
    CGContextTranslateCTM(cg,0,h);CGContextScaleCTM(cg,scale,-(double)scale);
    CGContextClearRect(cg,CGRectMake(0,0,320,180));
    CGContextClipToRect(cg,CGRectMake(r.rect[0],r.rect[1],r.rect[2],r.rect[3]));
    bool wraps=should_wrap(&r,trim);
    printf("case %u scale=%u wrap=%d trim=%d scroll=%d\n",id,scale,wraps,trim,scroll);
    if(wraps){
        CTFrameRef frame=frame_for(f,&r,(const uint8_t*)s);assert(frame);
        CFArrayRef lines=CTFrameGetLines(frame);CFIndex n=CFArrayGetCount(lines);assert(n>1);
        printf("lines %ld\n",(long)n);
        for(CFIndex i=0;i<n;i++){
            CTLineRef l=(CTLineRef)CFArrayGetValueAtIndex(lines,i);
            CGPoint origin;CTFrameGetLineOrigins(frame,CFRangeMake(i,1),&origin);
            float x=0,y=0;wrapped_origin(&r,l,origin,al,&x,&y);report_line(l,x,y,scale);paint_line(cg,l,x,y);
        }
        CFRelease(frame);
    }else{
        double tw=0;
#if defined(TEXT_ONLY)
        CTLineRef line=line_for(f,&r,(const uint8_t*)s,&tw);
#else
        Label *slot=NULL;CTLineRef line=copy_label(c,f,&r,(const uint8_t*)s,&tw,&slot);
#endif
        assert(line);CTLineRef draw=line;bool cut=should_truncate(&r,tw,scroll);
        if(cut){
#if defined(TEXT_ONLY)
            CTLineRef trunc=truncate_for(f,line,r.rect[2],&tw);
#else
            CTLineRef trunc=copy_truncated(c,slot,line,f,r.rect[2],&tw);
#endif
            if(trunc)draw=trunc;
        }
        if(id==2u||id==3u||id==4u)assert(cut&&draw!=line);
        if(id==5u||id==6u)assert(!cut&&draw==line);
        printf("cut request=%d actual=%d\n",cut,draw!=line);
        float x=0,y=0;draw_origin(&r,draw,draw==line,trim,al,tw,f,&x,&y);
        report_line(draw,x,y,scale);paint_line(cg,draw,x,y);
        if(draw!=line)CFRelease(draw);CFRelease(line);
    }
    assert(hash_bitmap(cg,w,h)>0);CGContextRelease(cg);CFRelease(f);
}
int main(void){
    @autoreleasepool{
        Context*c=calloc(1,sizeof *c);assert(c);
#if !defined(TEXT_ONLY)
        assert(c->device==nil&&c->queue==nil);
#endif
        for(unsigned sc=1;sc<=2;sc++){
            test_case(c,"Process CPU 11",0,0,false,false,220,20,sc,0);
            test_case(c,"CPU 0",2,1,true,false,80,24,sc,1);
            test_case(c,"Long process name that overflows",0,1,false,false,65,20,sc,2);
            test_case(c,"中文进程名字非常长且会截断",0,2,false,false,65,20,sc,3);
            test_case(c,"שלום مرحبا abc 123 very long",0,0,false,false,67,20,sc,4);
            test_case(c,"Long name but scroll clip",0,0,false,true,65,20,sc,5);
            test_case(c,"Overflow at 20 point width",0,0,false,false,20,20,sc,6);
            test_case(c,"English wraps over lines and the last line must stay visible",0,0,false,false,85,110,sc,7);
            test_case(c,"中文进程名字非常长。第二段文字。第三段文字。",0,1,false,false,75,110,sc,8);
            test_case(c,"مرحبا بالعالم שלום abc 123 שלום مرحبا بالعالم",0,2,false,false,90,110,sc,9);
            test_case(c,"A 👩‍💻 B 😀 é C 😀 D 👩‍💻 and more words",0,0,false,false,85,110,sc,10);
            test_case(c,"I l 1 0 12345678",4,2,false,false,160,20,sc,11);
        }
#if defined(TEXT_ONLY)
        ui_ct_destroy(c);
#else
        assert(c->device==nil&&c->queue==nil);
        clear_font_ids(c);txb_frame_cache_clear(c);ui_ct_destroy(&c->native_text);
#endif
        free(c);puts("TEXT_LAYOUT_OK");
    }
    return 0;
}
