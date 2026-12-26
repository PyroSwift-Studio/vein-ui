// Compare old and patched renderer text APIs without creating a Metal device/queue/window.
// Also build the native context without importing/linking Metal at all.
#if defined(TEXT_ONLY)
#include "native_text.h"
#if defined(TEST_OFFSETS)
#include "native_text_offsets.h"
#endif
#else
#if defined(STOCK)
#include "metal_stock.m"
#else
#include "metal_mac.m"
#endif
#endif
#include <assert.h>
#include <stdio.h>

#if defined(TEXT_ONLY)
typedef UiNativeText Context;
static float measure(Context *c,const char*s,float pt,uint32_t face,const char*family){
    return ui_ct_measure_text(c,(const uint8_t*)s,strlen(s),pt,face,(const uint8_t*)family,family?strlen(family):0);
}
static bool metrics(Context*c,float pt,uint32_t face,float m[4]){return ui_ct_font_metrics(c,pt,face,m);}
static bool bind_face(Context*c,uint8_t face,const char*name){
    CFStringRef n=CFStringCreateWithCString(NULL,name,kCFStringEncodingUTF8);
    CTFontDescriptorRef desc=n?family_desc(n,0):NULL;
    if(n)CFRelease(n);
    ui_ct_replace_face(c,face,desc);
    return desc!=NULL;
}
static void feature(Context*c,uint8_t face,const char*tag,int value,bool on){
    if(!on){ui_ct_replace_features(c,face,NULL);return;}
    CFNumberRef num=CFNumberCreate(NULL,kCFNumberIntType,&value);assert(num);
    CFStringRef name=CFStringCreateWithCString(NULL,tag,kCFStringEncodingASCII);assert(name);
    const void*keys[]={kCTFontOpenTypeFeatureTag,kCTFontOpenTypeFeatureValue};
    const void*values[]={name,num};
    CFDictionaryRef f=CFDictionaryCreate(NULL,keys,values,2,&kCFTypeDictionaryKeyCallBacks,&kCFTypeDictionaryValueCallBacks);assert(f);
    const void*items[]={f};CFArrayRef a=CFArrayCreate(NULL,items,1,&kCFTypeArrayCallBacks);assert(a);
    CFRelease(f);CFRelease(num);CFRelease(name);
    ui_ct_replace_features(c,face,a); // takes ownership
}
static void release_context(Context*c){ui_ct_destroy(c);}
#else
typedef UiMetal Context;
static float measure(Context*c,const char*s,float pt,uint32_t face,const char*family){
    return ui_metal_measure_text(c,(const uint8_t*)s,strlen(s),pt,face,(const uint8_t*)family,family?strlen(family):0);
}
static bool metrics(Context*c,float pt,uint32_t face,float m[4]){return ui_metal_font_metrics(c,pt,face,m);}
static bool bind_face(Context*c,uint8_t face,const char*name){return ui_metal_register_face(c,face,(const uint8_t*)name,strlen(name),0);}
static void feature(Context*c,uint8_t face,const char*tag,int value,bool on){
    char spec[32]={0};if(on)snprintf(spec,sizeof spec,"%s=%d",tag,value);
    assert(ui_metal_set_face_features(c,face,(const uint8_t*)spec,strlen(spec)));
}
static void release_context(Context*c){
#if defined(STOCK)
    for(uint32_t i=0;i<c->font_count;i++)if(c->fonts[i].font)CFRelease(c->fonts[i].font);
    for(uint32_t i=0;i<FACE_SLOTS;i++){
        if(c->faces[i].desc)CFRelease(c->faces[i].desc);
        if(c->faces[i].features)CFRelease(c->faces[i].features);
    }
#else
    ui_ct_destroy(&c->native_text);
#endif
    txb_frame_cache_clear(c);
}
#endif

#if !defined(TEXT_ONLY) || defined(TEST_OFFSETS)
static uint64_t offsets_for(Context*c,const uint8_t*s,uint64_t n,float pt,uint32_t face,const uint64_t*ix,uint64_t count,float*out,uint64_t cap) {
#if defined(TEXT_ONLY)
    return ui_ct_field_offsets(c,s,n,pt,face,ix,count,out,cap);
#else
    return ui_metal_field_offsets(c,s,n,pt,face,ix,count,out,cap);
#endif
}
#endif
static void row(Context*c,uint32_t face,float pt,const char*label,int group,const char*family) {
    float m[4]={0};
    assert(metrics(c,pt,face,m));assert(m[0]>0 && m[1]>=0 && m[3]>0);
    float w=measure(c,label,pt,face,family),w2=measure(c,label,pt,face,family);
    assert(isfinite(w)&&w>0&&w==w2);
    printf("text %d %u %a %a %a %a %a %a\n",group,face,(double)pt,(double)w,
        (double)m[0],(double)m[1],(double)m[2],(double)m[3]);
#if !defined(TEXT_ONLY) || defined(TEST_OFFSETS)
    const uint8_t*p=(const uint8_t*)label;size_t n=strlen(label);
    uint64_t ix[128];float offsets[128];size_t count=0;
    for(size_t i=0;i<n;i++)if((p[i]&0xc0)!=0x80)ix[count++]=i;
    ix[count++]=n;assert(count<128);
    uint64_t got=offsets_for(c,p,n,pt,face,ix,count,offsets,128);
    assert(got==count);
    printf("caret %d %u %a",group,face,(double)pt);
    for(size_t i=0;i<count;i++){assert(isfinite(offsets[i]));printf(" %a",(double)offsets[i]);}
    putchar('\n');
#endif
}
#if defined(TEST_OFFSETS)
static void offset_case(Context*c,const char*label,unsigned group,bool tiny) {
    size_t n=strlen(label);
    uint64_t*ix=calloc(n+1,sizeof *ix);float*out=calloc(n+1,sizeof *out);assert(ix&&out);
    uint64_t count=0;
    if(tiny){ix[count++]=0; ix[count++]=0; ix[count++]=n;}
    else {for(size_t i=0;i<n;i++)if(((uint8_t)label[i]&0xc0)!=0x80)ix[count++]=i;ix[count++]=n;}
    assert(offsets_for(c,(const uint8_t*)label,n,13,0,ix,count,out,n+1)==count);
    if(group==5){
        // Prove the intended >32-run branch, rather than infer from the input pattern.
#if defined(TEXT_ONLY)
        CTFontRef f=ui_ct_copy_font(c,txb_size_milli(13),0);
#else
        CTFontRef f=copy_font(c,txb_size_milli(13),0);
#endif
        assert(f);
        NSString*text=[[NSString alloc] initWithUTF8String:label];
        NSAttributedString*a=[[NSAttributedString alloc] initWithString:text attributes:@{(__bridge NSString*)kCTFontAttributeName:(__bridge id)f}];
        CTLineRef l=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)a);assert(l);
        CFIndex runs=CFArrayGetCount(CTLineGetGlyphRuns(l));assert(runs>32);
        printf("BIDI_RUNS %ld\n",(long)runs);CFRelease(l);CFRelease(f);
    }
    if(group==4)assert(n>512);
    printf("cluster %u %llu",group,(unsigned long long)count);
    for(uint64_t i=0;i<count;i++){assert(isfinite(out[i]));printf(" %a",(double)out[i]);}
    putchar('\n');
    free(ix);free(out);
}
static void offset_stress(Context*c) {
    offset_case(c,"👩‍💻 café אבג",1,false);
    offset_case(c,"RTL مرحبا 123",2,true);
    offset_case(c,"⁧עברית⁩ abc ⁦XYZ⁩",3,false);
    char long_ascii[641];memset(long_ascii,'x',640);long_ascii[640]=0;
    offset_case(c,long_ascii,4,false); // >512 UTF16 stack slots
    char many_runs[1024]={0};const char*pair="abc אבג ";
    for(unsigned i=0;i<48;i++)strcat(many_runs,pair);
    offset_case(c,many_runs,5,false); // >32 shaped BiDi runs, heap fallback
    const uint8_t bad[]={0xff};const uint8_t label[]="abc";
    uint64_t valid[]={0,1,3},descending[]={0,3,1},outside[]={0,4};float out[3];
    assert(offsets_for(c,label,3,13,0,valid,3,out,2)==0);
    assert(offsets_for(c,label,3,13,0,descending,3,out,3)==0);
    assert(offsets_for(c,label,3,13,0,outside,2,out,3)==0);
    assert(offsets_for(c,label,3,NAN,0,valid,3,out,3)==0);
    assert(offsets_for(c,bad,1,13,0,valid,1,out,3)==0);
    puts("OFFSET_NEGATIVE_OK");
}
#endif
int main(void){
    @autoreleasepool {
        Context*c=calloc(1,sizeof *c);assert(c);
#if !defined(TEXT_ONLY)
        assert(c->device==nil&&c->queue==nil);
#endif
        const char*labels[]={"Process 0","CPU 1234.56%", "I l 1 O 0", "中文测量", "é café", "A 😀 B", "abc שלום مرحبا", "111111","888888"};
        const float sizes[]={6.0f,12.0f,13.03125f,16.0f,36.0f};
        for(uint32_t face=0;face<=6;face++)for(size_t sz=0;sz<5;sz++)for(int i=0;i<9;i++)row(c,face,sizes[sz],labels[i],i,NULL);
        assert(bind_face(c,16,"Helvetica"));
        for(int i=0;i<9;i++)row(c,16,13,labels[i],20+i,NULL);
        float first=measure(c,"MMMMiii",13,16,NULL);
        assert(bind_face(c,16,"Menlo"));
        assert(first!=measure(c,"MMMMiii",13,16,NULL));
        for(int i=0;i<9;i++)row(c,16,13,labels[i],40+i,NULL);
        for(int i=0;i<9;i++)row(c,0,13,labels[i],60+i,"Menlo");
        for(int i=0;i<9;i++)row(c,0,13,labels[i],80+i,"/System/Library/Fonts/Menlo.ttc");
        row(c,0,13,"office ffi fi",100,NULL);
        feature(c,0,"liga",0,true);
        row(c,0,13,"office ffi fi",101,NULL);
        feature(c,0,"liga",0,false);
        row(c,0,13,"office ffi fi",102,NULL);
        assert(measure(c,"",13,0,NULL)==0 && measure(c,"bad",0,0,NULL)==0 && measure(c,"bad",NAN,0,NULL)==0);
        // Cache exhaustion, then revisit the first key; renderer and standalone use same font LRU.
        float before=measure(c,"sample",10,0,NULL);
        for(unsigned i=0;i<300;i++)assert(measure(c,"sample",7+i*.125f,0,NULL)>0);
        assert(before==measure(c,"sample",10,0,NULL));
#if defined(TEST_OFFSETS)
        offset_stress(c);
        assert(bind_face(c,16,"Helvetica"));
        float kern_before=measure(c,"AVATAR AVAV",36,16,NULL);
        feature(c,16,"kern",0,true);
        float kern_off=measure(c,"AVATAR AVAV",36,16,NULL);
        row(c,16,36,"AVATAR AVAV",103,NULL);
        feature(c,16,"kern",0,false);
        assert(kern_before==measure(c,"AVATAR AVAV",36,16,NULL));
        printf("FEATURE_KERN_WIDTH before=%a disabled=%a\n",(double)kern_before,(double)kern_off);
        float digit_before=measure(c,"111111",36,0,NULL);
        feature(c,0,"tnum",1,true);
        float digit_tab=measure(c,"111111",36,0,NULL);
        assert(digit_before!=digit_tab);
        row(c,0,36,"111111",104,NULL);
        feature(c,0,"tnum",1,false);
        assert(digit_before==measure(c,"111111",36,0,NULL));
        printf("FEATURE_TABULAR_WIDTH before=%a enabled=%a\n",(double)digit_before,(double)digit_tab);
#endif
#if !defined(TEXT_ONLY)
        assert(c->device==nil&&c->queue==nil);
#else
        printf("context_bytes %zu\n",sizeof *c);
#endif
        release_context(c);free(c);
        puts("TEXT_OK");
    }
    return 0;
}
