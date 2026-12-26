/* Isolated #124 tracer: exact pinned Blood QuadInst/TextRun/StrokeInst packets,
 * existing DirectWrite glyph atlas, CPU linear-premultiplied RGBA and DIB blit.
 * No GPU/WARP device or production presentation authority. */
#include <windows.h>
#include <psapi.h>
#include <stdio.h>
#include <stdlib.h>
#include <limits.h>
#include "../../pkg/ui/win/ui_win.h"
#include "../../pkg/ui/ui_clips.h"

#define WIDTH 960
#define HEIGHT 680
#define GLYPH_CAP 16384u
#define RASTER_CLIPS 1024u
typedef struct Pixel { uint8_t r,g,b,a; } Pixel;
typedef struct Bitmap { Pixel *pixels; uint32_t *dib; int w,h; } Bitmap;
static HWND hwnd;
static UiText *text_engine;
static Bitmap retained,front;
static uint64_t draws;
static bool paint_ok;
static uint8_t srgb[256];

static float clamp01(float x){return fminf(1,fmaxf(0,x));}
static uint8_t byte(float x){return (uint8_t)lroundf(clamp01(x)*255);}
static float enc(float x){return x<=.0031308f?12.92f*x:1.055f*powf(x,1.f/2.4f)-.055f;}
static float dec(float x){return x<=.04045f?x/12.92f:powf((x+.055f)/1.055f,2.4f);}
static bool finite4(blood_f32x4 v){for(int i=0;i<4;i++)if(!isfinite(v[i])||fabsf(v[i])>32768)return false;return true;}
static bool zero4(blood_f32x4 v){return v[0]==0&&v[1]==0&&v[2]==0&&v[3]==0;}
static bool halfzero(blood_f16x4 v){return v[0]==0&&v[1]==0&&v[2]==0&&v[3]==0;}
static bool rectok(blood_f32x4 v){return finite4(v)&&v[2]>=0&&v[3]>=0;}
static bool inkok(blood_f16x4 v){if(!isfinite((float)v[3])||v[3]<0||v[3]>1)return false;for(int i=0;i<3;i++)if(!isfinite((float)v[i])||v[i]<0||v[i]>v[3])return false;return true;}
static uint32_t runclip(const TextRun*r){uint32_t n;memcpy(&n,&r->clip,sizeof(n));return n;}
static bool goodclip(uint32_t n,const ClipRect*c,uint64_t cn){return n==UI_NO_CLIP||(n<cn&&rectok(c[n].rect)&&zero4(c[n].radii));}
static bool inside(blood_f32x4 v,float x,float y){return x>=v[0]&&x<v[0]+v[2]&&y>=v[1]&&y<v[1]+v[3];}
static bool inclip(uint32_t n,const ClipRect*c,float x,float y){return n==UI_NO_CLIP||inside(c[n].rect,x,y);}
static int lower(float x,int cap){return (int)fmaxf(0,fminf((float)cap,floorf(x)));}
static int upper(float x,int cap){return (int)fmaxf(0,fminf((float)cap,ceilf(x)));}
static void blend(Pixel *d,blood_f16x4 ink,float coverage){
    float a=(float)ink[3]*coverage, inv=1-a;
    d->r=byte((float)ink[0]*coverage+(float)d->r/255*inv);
    d->g=byte((float)ink[1]*coverage+(float)d->g/255*inv);
    d->b=byte((float)ink[2]*coverage+(float)d->b/255*inv);
    d->a=byte(a+(float)d->a/255*inv);
}
static void dispose(Bitmap*b){free(b->pixels);free(b->dib);memset(b,0,sizeof(*b));}
static void draw_quad(Bitmap*b,const QuadInst*q,const ClipRect*c,float s){
    uint32_t ix=(q->flags&UI_FLAG_CLIP_INDEX)?q->flags>>16:UI_NO_CLIP;
    for(int y=lower(q->rect[1]*s,b->h);y<upper((q->rect[1]+q->rect[3])*s,b->h);y++)
      for(int x=lower(q->rect[0]*s,b->w);x<upper((q->rect[0]+q->rect[2])*s,b->w);x++){
        float px=((float)x+.5f)/s,py=((float)y+.5f)/s;
        if(inside(q->rect,px,py)&&inclip(ix,c,px,py)&&((q->flags&UI_FLAG_CLIP_INDEX)||zero4(q->clip)||inside(q->clip,px,py)))
          blend(&b->pixels[(size_t)y*b->w+x],q->fill,1);
      }
}
static void draw_stroke(Bitmap*b,const StrokeInst*q,const ClipRect*c,float s){
    float x0=q->ctrl[0],y0=q->ctrl[1],x1=q->end_w[0],y1=q->end_w[1],hw=q->end_w[2];
    float dx=x1-x0,dy=y1-y0,len2=dx*dx+dy*dy,pad=hw+1/s;
    bool roundcap=(q->meta[2]&1u)!=0;
    if(len2<=0&&!roundcap)return;
    for(int y=lower((fminf(y0,y1)-pad)*s,b->h);y<upper((fmaxf(y0,y1)+pad)*s,b->h);y++)
      for(int x=lower((fminf(x0,x1)-pad)*s,b->w);x<upper((fmaxf(x0,x1)+pad)*s,b->w);x++){
        float px=((float)x+.5f)/s,py=((float)y+.5f)/s;
        if(!inclip(q->meta[0],c,px,py))continue;
        float t=len2>0?((px-x0)*dx+(py-y0)*dy)/len2:0;
        if(!roundcap&&(t<0||t>1))continue;
        t=clamp01(t);
        float d=hypotf(px-(x0+t*dx),py-(y0+t*dy));
        float a=clamp01(.5f+(hw-d)*s);
        if(a>0)blend(&b->pixels[(size_t)y*b->w+x],q->ink,a);
      }
}
static float sample(const uint8_t*atlas,float u,float v){
    int x=(int)floorf(u*UI_ATLAS_DIM),y=(int)floorf(v*UI_ATLAS_DIM);
    if(x<0||y<0||x>=(int)UI_ATLAS_DIM||y>=(int)UI_ATLAS_DIM)return 0;
    return (float)atlas[(size_t)y*UI_ATLAS_DIM+x]/255;
}
static float adjusted_cov(float a,float lum,float ink_srgb,float bg){
    float bg_lin=dec(bg),den=lum-bg_lin;
    return fabsf(den)<.02f?a:clamp01((dec(bg+(ink_srgb-bg)*a)-bg_lin)/den);
}
static float text_cov(float a,blood_f16x4 color,unsigned pol){
    float lum=clamp01((.2126f*(float)color[0]+.7152f*(float)color[1]+.0722f*(float)color[2])/fmaxf((float)color[3],1e-6f));
    float es=enc(lum);
    if(pol==1)return adjusted_cov(a,lum,es,.94f);
    if(pol==2)return adjusted_cov(a,lum,es,.06f);
    float t=clamp01((es-.35f)/.30f);t=t*t*(3-2*t);
    return adjusted_cov(a,lum,es,.94f)*(1-t)+adjusted_cov(a,lum,es,.06f)*t;
}
static void draw_glyph(Bitmap*b,const GlyphInst*g,const ClipRect*c,uint32_t cn,const uint8_t*atlas,float s){
    float x0=floorf(g->pos[0]),y0=floorf(g->pos[1]),fx=g->pos[0]-x0,fy=g->pos[1]-y0;
    float w=(float)g->size[0],h=(float)g->size[1],u0=(float)g->uv_pos[0],v0=(float)g->uv_pos[1];
    float du=(float)g->uv_size[0]/fmaxf(w,1),dv=(float)g->uv_size[1]/fmaxf(h,1),tx=1.f/UI_ATLAS_DIM;
    uint32_t clip=g->clip_ix&0xffffu,pol=g->clip_ix>>30u;
    if(clip>=cn||w<=0||h<=0)return;
    for(int y=lower(y0,b->h);y<upper(y0+h+ceilf(fy),b->h);y++)
      for(int x=lower(x0,b->w);x<upper(x0+w+ceilf(fx),b->w);x++){
        float px=(float)x+.5f,py=(float)y+.5f,cx=px-x0,cy=py-y0;
        if(!inside(c[clip].rect,px/s,py/s))continue;
        float u=u0+cx*du,v=v0+cy*dv;
        float a=(cx<=w&&cy<=h)?sample(atlas,u,v):0;
        float b10=(cx>=1&&cy<=h)?sample(atlas,u-tx,v):0;
        float b01=(cy>=1&&cx<=w)?sample(atlas,u,v-tx):0;
        float b11=(cx>=1&&cy>=1)?sample(atlas,u-tx,v-tx):0;
        float cov=(a*(1-fx)+b10*fx)*(1-fy)+(b01*(1-fx)+b11*fx)*fy;
        if(cov>.002f)blend(&b->pixels[(size_t)y*b->w+x],g->color,text_cov(cov,g->color,pol));
      }
}
static LRESULT CALLBACK window_proc(HWND w,UINT msg,WPARAM wp,LPARAM lp){
    if(msg==WM_ERASEBKGND)return 1;
    if(msg==WM_PAINT){
        PAINTSTRUCT ps;HDC dc=BeginPaint(w,&ps);RECT r;
        if(dc&&front.dib&&GetClientRect(w,&r)){
            BITMAPINFO bi={0};bi.bmiHeader.biSize=sizeof(BITMAPINFOHEADER);bi.bmiHeader.biWidth=front.w;bi.bmiHeader.biHeight=-front.h;
            bi.bmiHeader.biPlanes=1;bi.bmiHeader.biBitCount=32;bi.bmiHeader.biCompression=BI_RGB;
            int rc=StretchDIBits(dc,0,0,r.right,r.bottom,0,0,front.w,front.h,front.dib,&bi,DIB_RGB_COLORS,SRCCOPY);
            paint_ok=rc!=GDI_ERROR&&rc>0;if(paint_ok){draws++;fprintf(stderr,"CPU_RASTER_DRAW count=%llu visible=%d bitmap_w=%d bitmap_h=%d client_w=%ld client_h=%ld dpi=%u\n",(unsigned long long)draws,IsWindowVisible(w),front.w,front.h,r.right,r.bottom,GetDpiForWindow(w));}
        }
        EndPaint(w,&ps);return 0;
    }
    if(msg==WM_CLOSE){DestroyWindow(w);return 0;}
    if(msg==WM_DESTROY){if(hwnd==w)hwnd=NULL;return 0;}
    return DefWindowProcW(w,msg,wp,lp);
}
static uint64_t now_ns(void){LARGE_INTEGER q,f;QueryPerformanceCounter(&q);QueryPerformanceFrequency(&f);return (uint64_t)(q.QuadPart/f.QuadPart)*1000000000ull+(uint64_t)((q.QuadPart%f.QuadPart)*1000000000ull/f.QuadPart);}
uint64_t vein_cpu_open(void){
    if(hwnd||text_engine)return 0;
    text_engine=ui_text_create(1);if(!text_engine)return 0;
    for(unsigned i=0;i<256;i++)srgb[i]=byte(enc((float)i/255));
    WNDCLASSW wc={0};wc.lpfnWndProc=window_proc;wc.hInstance=GetModuleHandleW(NULL);wc.lpszClassName=L"VeinCpuPacket124Owned";
    if(!RegisterClassW(&wc)){ui_text_destroy(text_engine);text_engine=NULL;return 0;}
    RECT r={0,0,WIDTH,HEIGHT};AdjustWindowRectEx(&r,WS_OVERLAPPEDWINDOW,FALSE,WS_EX_NOACTIVATE);
    hwnd=CreateWindowExW(WS_EX_NOACTIVATE,wc.lpszClassName,L"Vein CPU retained packet tracer (owned)",WS_OVERLAPPEDWINDOW,CW_USEDEFAULT,CW_USEDEFAULT,r.right-r.left,r.bottom-r.top,NULL,NULL,wc.hInstance,NULL);
    if(!hwnd){UnregisterClassW(wc.lpszClassName,wc.hInstance);ui_text_destroy(text_engine);text_engine=NULL;return 0;}
    ShowWindow(hwnd,SW_SHOWNOACTIVATE);return 1;
}
void vein_cpu_wait(uint64_t ms){
    uint64_t end=now_ns()+ms*1000000ull;
    while(hwnd&&now_ns()<end){
        MSG m;while(PeekMessageW(&m,NULL,0,0,PM_REMOVE)){TranslateMessage(&m);DispatchMessageW(&m);}
        uint64_t now=now_ns();if(now>=end)break;
        DWORD delay=(DWORD)((end-now+999999)/1000000);
        MsgWaitForMultipleObjectsEx(0,NULL,delay,QS_ALLINPUT,MWMO_INPUTAVAILABLE);
    }
}
uint64_t vein_cpu_scale(void){return hwnd?(uint64_t)GetDpiForWindow(hwnd)*1000/96:0;}
uint64_t vein_cpu_draws(void){return draws;}
uint64_t vein_cpu_submit(uint64_t scale,uint64_t display,const QuadInst*q,uint64_t qn,const TextRun*r,uint64_t rn,const uint8_t*text,uint64_t tn,const StrokeInst*s,uint64_t sn,const ClipRect*clips,uint64_t cn,uint64_t tris,uint64_t icons,uint64_t images,uint64_t glyphs){
    if(!text_engine|| (display&&!hwnd))return 5;
    if(scale!=1&&scale!=2)return 3;
    if(qn>512||rn>128||sn>512||cn>RASTER_CLIPS||rn>RASTER_CLIPS-cn||tn>65536)return 3;
    if((qn&&!q)||(rn&&!r)||(sn&&!s)||(cn&&!clips)||(tn&&!text))return 3;
    if(tris||icons||images||glyphs)return 2;
    for(uint64_t i=0;i<qn;i++){
        const QuadInst*a=&q[i];
        if(a->kind||!halfzero(a->radii)||!halfzero(a->border)||!halfzero(a->shadow)||(a->flags&~(UI_FLAG_OVERLAY|UI_FLAG_CLIP_INDEX|UI_FLAG_DRAW_BAND_MASK|0xffff0000u)))return 2;
        if(!rectok(a->rect)||!inkok(a->fill))return 3;
        if(a->flags&UI_FLAG_CLIP_INDEX){if(!goodclip(a->flags>>16,clips,cn))return 2;}
        else if((a->flags>>16)||!rectok(a->clip))return 3;
    }
    ui_text_set_scale(text_engine,(float)scale);ui_text_begin_frame(text_engine);
    for(uint64_t i=0;i<rn;i++){
        const TextRun*a=&r[i];
        if(a->face!=0||(a->align&UI_RUN_TRIM_CAP)||(a->align&3)==3||a->shift[0]!=0||a->shift[1]!=0||a->loose!=0||a->fade_y!=0)return 2;
        if(!a->size_milli||!rectok(a->rect)||a->byte_off>tn||a->byte_len>tn-a->byte_off)return 3;
        if(a->rect[3]>a->size_milli/16.f*2.2f)return 2;
        if((a->align&UI_RUN_BANDED)&&!(a->align&UI_RUN_CLIP_INDEX))return 3;
        if(a->align&UI_RUN_CLIP_INDEX){if(!goodclip(runclip(a),clips,cn))return 2;}
        else if(!rectok(a->clip))return 3;
        if(a->byte_len){
            if(memchr(text+a->byte_off,'\n',a->byte_len)||memchr(text+a->byte_off,'\r',a->byte_len))return 2;
            if(MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,(const char*)text+a->byte_off,(int)a->byte_len,NULL,0)<=0)return 3;
            float width=ui_text_measure(text_engine,(float)scale,text+a->byte_off,a->byte_len,a->size_milli/16.f,0,NULL,0);
            if(!isfinite(width)||width<=0)return 3;
            if(width>a->rect[2])return 2;
        }
    }
    for(uint64_t i=0;i<sn;i++){
        const StrokeInst*a=&s[i];
        if(a->meta[3]!=0||a->meta[1]!=255||(a->meta[2]&~(1u|UI_STROKE_OVERLAY|UI_STROKE_BAND_MASK))||a->arc[0]!=0||a->arc[2]!=0||a->arc[3]!=0||a->arc[1]!=1)return 2;
        if(!finite4(a->ctrl)||!finite4(a->end_w)||a->end_w[2]<=0||!inkok(a->ink))return 3;
        if(!goodclip(a->meta[0],clips,cn))return 2;
    }
    ClipRect *cs=calloc(RASTER_CLIPS,sizeof(*cs));GlyphInst *gs=calloc(GLYPH_CAP,sizeof(*gs));
    Bitmap out={.w=WIDTH*(int)scale,.h=HEIGHT*(int)scale};
    size_t count=(size_t)out.w*out.h;
    out.pixels=calloc(count,sizeof(Pixel));if(display)out.dib=malloc(count*4);
    if(!cs||!gs||!out.pixels||(display&&!out.dib)){free(cs);free(gs);dispose(&out);return 4;}
    if(cn)memcpy(cs,clips,(size_t)cn*sizeof(*cs));uint32_t nclip=(uint32_t)cn,ng=0,starts[2][256]={0},ends[2][256]={0};
    uint32_t mask[2][UI_BAND_MASK_WORDS]={{0}};
    for(uint64_t i=0;i<qn;i++)ui_band_mask_set(mask[!!(q[i].flags&UI_FLAG_OVERLAY)],ui_draw_band(q[i].flags));
    for(uint64_t i=0;i<sn;i++)ui_band_mask_set(mask[!!(s[i].meta[2]&UI_STROKE_OVERLAY)],ui_stroke_band(&s[i]));
    for(uint64_t i=0;i<rn;i++)ui_band_mask_set(mask[!!(r[i].align&UI_RUN_OVERLAY)],ui_run_band(&r[i]));
    for(unsigned layer=0;layer<2;layer++)for(unsigned band=0;band<256;band++){
        if(!ui_band_mask_has(mask[layer],band))continue;
        starts[layer][band]=ng;
        for(uint64_t i=0;i<rn;i++){
            if((unsigned)!!(r[i].align&UI_RUN_OVERLAY)!=layer||ui_run_band(&r[i])!=band||!r[i].byte_len||!r[i].rgba[3])continue;
            uint32_t added=ui_text_shape_band(text_engine,&r[i],1,text,tn,layer!=0,band,gs,ng,GLYPH_CAP,cs,&nclip,RASTER_CLIPS,(uint32_t)cn);
            bool spaces=true;for(uint32_t j=0;j<r[i].byte_len;j++)if(text[r[i].byte_off+j]!=' '){spaces=false;break;}
            if(!added&&!spaces){free(cs);free(gs);dispose(&out);return 2;}
            ng+=added;
            if(ng>=GLYPH_CAP){free(cs);free(gs);dispose(&out);return 2;}
        }
        if(ng>=GLYPH_CAP){free(cs);free(gs);dispose(&out);return 2;}
        ends[layer][band]=ng;
    }
    if(rn&&ng==0){free(cs);free(gs);dispose(&out);return 2;}
    const uint8_t*atlas=ui_text_atlas(text_engine);
    if(ng&&!atlas){free(cs);free(gs);dispose(&out);return 4;}
    for(unsigned layer=0;layer<2;layer++)for(unsigned band=0;band<256;band++){
        if(!ui_band_mask_has(mask[layer],band))continue;
        for(uint64_t i=0;i<qn;i++)if((unsigned)!!(q[i].flags&UI_FLAG_OVERLAY)==layer&&ui_draw_band(q[i].flags)==band)draw_quad(&out,&q[i],cs,(float)scale);
        for(uint64_t i=0;i<sn;i++)if((unsigned)!!(s[i].meta[2]&UI_STROKE_OVERLAY)==layer&&ui_stroke_band(&s[i])==band)draw_stroke(&out,&s[i],cs,(float)scale);
        for(uint32_t i=starts[layer][band];i<ends[layer][band];i++)draw_glyph(&out,&gs[i],cs,nclip,atlas,(float)scale);
    }
    free(cs);free(gs);
    if(display){
        // The DIB is an opaque sRGB witness, composited against dark neutral at delivery only.
        // Pixel/hash observers always inspect the transparent linear-premultiplied packet.
        for(size_t i=0;i<count;i++){Pixel v=out.pixels[i];unsigned d=(255u-v.a)*2u/255u;
            out.dib[i]=((uint32_t)srgb[v.r+d]<<16)|((uint32_t)srgb[v.g+d]<<8)|srgb[v.b+d];}
        Bitmap old=front;front=(Bitmap){.dib=out.dib,.w=out.w,.h=out.h};out.dib=NULL;
        paint_ok=false;InvalidateRect(hwnd,NULL,FALSE);UpdateWindow(hwnd);
        if(!paint_ok){dispose(&front);front=old;dispose(&out);return 5;}
        dispose(&old);
    }
    dispose(&retained);retained=out;return 1;
}
uint64_t vein_cpu_pixel(uint64_t x,uint64_t y){
    if(!retained.pixels||x>=(uint64_t)retained.w||y>=(uint64_t)retained.h)return 0;
    Pixel p=retained.pixels[(size_t)y*retained.w+x];return ((uint64_t)p.r<<24)|((uint64_t)p.g<<16)|((uint64_t)p.b<<8)|p.a;
}
uint64_t vein_cpu_ink(uint64_t x,uint64_t y,uint64_t w,uint64_t h){
    if(!retained.pixels||x>(uint64_t)retained.w||w>(uint64_t)retained.w-x||y>(uint64_t)retained.h||h>(uint64_t)retained.h-y)return 0;
    uint64_t n=0;for(uint64_t j=y;j<y+h;j++)for(uint64_t i=x;i<x+w;i++){uint64_t p=vein_cpu_pixel(i,j);if((p>>24)>160&&((p>>16)&255)>160&&((p>>8)&255)>160)n++;}return n;
}
uint64_t vein_cpu_hash(void){if(!retained.pixels)return 0;uint64_t h=1469598103934665603ull;const uint8_t*p=(const uint8_t*)retained.pixels;for(size_t i=0;i<(size_t)retained.w*retained.h*4;i++){h^=p[i];h*=1099511628211ull;}return h;}
uint64_t vein_cpu_selftest(void){
    QuadInst q[3]={0};ClipRect c={.rect={10,10,10,20},.radii={0}};
    for(int i=0;i<3;i++)q[i].rect=(blood_f32x4){10,10,20,20};
    q[0].fill=ui_f16x4(0,0,1,1);q[0].flags=UI_FLAG_OVERLAY|UI_FLAG_CLIP_INDEX;
    q[1].fill=ui_f16x4(0,1,0,1);q[1].flags=1u<<UI_FLAG_DRAW_BAND_SHIFT;
    q[2].fill=ui_f16x4(1,0,0,1);
    if(vein_cpu_submit(1,0,q,3,NULL,0,NULL,0,NULL,0,&c,1,0,0,0,0)!=1)return 0;
    if(vein_cpu_pixel(15,15)!=0x0000ffffull||vein_cpu_pixel(25,15)!=0x00ff00ffull||vein_cpu_pixel(31,15)!=0)return 0;
    uint64_t h=vein_cpu_hash();q[0].flags|=1u<<16;
    if(vein_cpu_submit(1,0,q,3,NULL,0,NULL,0,NULL,0,&c,1,0,0,0,0)!=2||vein_cpu_hash()!=h)return 0;
    fprintf(stderr,"CPU_RASTER_ORDER base_band=1 overlay=1 indexed_clip=1 refusal_atomic=1\n");return 1;
}
static uint64_t filetime64(FILETIME f){return ((uint64_t)f.dwHighDateTime<<32)|f.dwLowDateTime;}
void vein_cpu_mark(uint64_t tag){
    FILETIME c,e,k,u;PROCESS_MEMORY_COUNTERS_EX m={0};m.cb=sizeof(m);HANDLE p=GetCurrentProcess();
    BOOL ok=GetProcessTimes(p,&c,&e,&k,&u)&&GetProcessMemoryInfo(p,(PROCESS_MEMORY_COUNTERS*)&m,sizeof(m));
    uint64_t cpu=ok?(filetime64(k)+filetime64(u))/10:0;
    fprintf(stderr,"CPU_RASTER_MARK tag=%llu ns=%llu cpu_us=%llu rss=%llu private_commit=%llu valid=%d draws=%llu\n",(unsigned long long)tag,(unsigned long long)now_ns(),(unsigned long long)cpu,(unsigned long long)m.WorkingSetSize,(unsigned long long)m.PrivateUsage,!!ok,(unsigned long long)draws);
}
uint64_t vein_cpu_close(void){
    if(hwnd){HWND owned=hwnd;DestroyWindow(owned);if(IsWindow(owned))return 0;hwnd=NULL;}
    dispose(&front);dispose(&retained);if(text_engine){ui_text_destroy(text_engine);text_engine=NULL;}
    UnregisterClassW(L"VeinCpuPacket124Owned",GetModuleHandleW(NULL));return 1;
}
