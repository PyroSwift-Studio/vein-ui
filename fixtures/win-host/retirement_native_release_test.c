/* Actual strict typed image-release witness; source/compile stage only.
 * Include the pinned native translation unit once, with all diagnostic macros.
 * Future run must be separately reviewed and authorized, WARP/headless only. */
#if !defined(UI_WIN_TEST) || !defined(UI_WIN_RETIREMENT_HEADLESS_TEST) || !defined(UI_WIN_RETIREMENT_FAULT_TEST)
#error retirement_native_release_test requires all three diagnostic macros
#endif
#include "d3d12_win.c"
#include <objbase.h>
#define CHECK(test) do { if (!(test)) { fprintf(stderr,"FAIL line %d\n",__LINE__); goto cleanup; } } while (0)

static bool key_equal(UiWinNativeImageKey a,UiWinNativeImageKey b) {
    return a.owner==b.owner && a.device_gen==b.device_gen && a.slot==b.slot &&
        a.incarnation==b.incarnation;
}
int main(void) {
    UiWinSurface surf={.kind=UI_WIN_SURFACE_HEADLESS,.hwnd=NULL,.prefer_warp=true};
    UiGpu *g=NULL;
    int rc=1;
    HRESULT co=CoInitializeEx(NULL,COINIT_MULTITHREADED);
    if(FAILED(co)) return 1;
    g=ui_gpu_create(&surf,17u,13u,1.0f);
    UiWinAdapterInfo info={0};
    CHECK(g && ui_gpu_adapter_info(g,&info,NULL,0uLL) && info.is_warp==1u);
    uint8_t rgba[16]={255,0,0,255,0,255,0,255,0,0,255,255,255,255,255,255};
    uint32_t image=ui_gpu_upload_image(g,0u,rgba,sizeof(rgba),2u,2u);
    CHECK(image!=0u);
    UiWinNativeImageKey key={0},again={0};
    CHECK(ui_gpu_native_image_claim(g,image,&key));
    CHECK(ui_gpu_native_image_claim(g,image,&again) && key_equal(key,again));
    CHECK(key.owner && key.device_gen && key.incarnation && key.slot==image);
    ID3D12Resource *tex=g->images[image-1u].tex;
    CHECK(tex!=NULL && g->images[image-1u].native_claimed);
    UiWinNativeImageKey wrong=key;
    wrong.owner++;
    CHECK(ui_gpu_native_image_release(g,wrong)==UI_WIN_NATIVE_RELEASE_STALE);
    wrong=key;wrong.device_gen++;
    CHECK(ui_gpu_native_image_release(g,wrong)==UI_WIN_NATIVE_RELEASE_STALE);
    wrong=key;wrong.incarnation++;
    CHECK(ui_gpu_native_image_release(g,wrong)==UI_WIN_NATIVE_RELEASE_STALE);
    wrong=key;wrong.slot=0u;
    CHECK(ui_gpu_native_image_release(g,wrong)==UI_WIN_NATIVE_RELEASE_STALE);
    /* A claimed slot cannot be freed by a legacy void release or replaced
     * by a same-slot upload, even when the old GPU work is known retired. */
    uint64_t prior_exec=g->fault_executions;
    ui_gpu_release_image(g,image);
    CHECK(ui_gpu_upload_image(g,image,rgba,sizeof(rgba),2u,2u)==0u);
    CHECK(g->images[image-1u].tex==tex && g->fault_executions==prior_exec);

    /* Actual render with one omitted Signal, actual rescue, withheld
     * completion. Release ACK must remain pending without freeing texture. */
    QuadInst q={0};q.rect=(blood_f32x4){0,0,17,13};q.fill=ui_f16x4(1,0,0,1);
    ImageInst draw={0};
    draw.rect=(blood_f32x4){1,1,10,10};
    draw.uv=(blood_f32x4){0,0,1,1};
    draw.tint=ui_f16x4(1,1,1,1);draw.image=image;
    uint32_t ri=g->ring_ix;
    g->fault_armed=true;g->fault_kind=UI_WIN_WORK_RENDER;
    CHECK(ui_gpu_render(g,&q,1u,NULL,0u,NULL,0u,NULL,0u,NULL,0u,&draw,1u,NULL,0u,0.0f,0uLL)==0uLL);
    CHECK(g->imgs[0].image==image && g->ring_fence[ri]==g->retirement.last_queued);
    CHECK(!g->fault_armed && g->fault_hold_completion &&
        ui_win_retire_status(&g->retirement)==UI_WIN_RETIRE_PENDING && g->retirement.rescue_used);
    CHECK(ui_gpu_native_image_release(g,key)==UI_WIN_NATIVE_RELEASE_PENDING);
    CHECK(g->images[image-1u].tex==tex && g->images[image-1u].native_claimed &&
        g->native_image_last_release[image-1u]==0uLL);
    CHECK(ui_gpu_native_image_release(g,key)==UI_WIN_NATIVE_RELEASE_PENDING);
    CHECK(g->images[image-1u].tex==tex);
    puts("NATIVE_RELEASE_PENDING_RETAINS_EXACT_TEXTURE_OK");

    g->fault_hold_completion=false;
    /* The typed call performs actual same-fence drain. */
    CHECK(ui_gpu_native_image_release(g,key)==UI_WIN_NATIVE_RELEASE_RELEASED);
    CHECK(g->images[image-1u].tex==NULL);
    CHECK(ui_gpu_native_image_release(g,key)==UI_WIN_NATIVE_RELEASE_ALREADY_RELEASED);
    puts("NATIVE_RELEASE_ACK_EXACT_ONCE_OK");

    CHECK(ui_gpu_upload_image(g,image,rgba,sizeof(rgba),2u,2u)==image);
    UiWinNativeImageKey fresh={0};
    CHECK(ui_gpu_native_image_claim(g,image,&fresh));
    CHECK(fresh.owner==key.owner && fresh.device_gen==key.device_gen && fresh.slot==key.slot &&
        fresh.incarnation>key.incarnation);
    ID3D12Resource *new_tex=g->images[image-1u].tex;
    CHECK(new_tex && ui_gpu_native_image_release(g,key)==UI_WIN_NATIVE_RELEASE_STALE);
    CHECK(g->images[image-1u].tex==new_tex);
    CHECK(ui_gpu_native_image_release(g,fresh)==UI_WIN_NATIVE_RELEASE_RELEASED);
    CHECK(ui_gpu_native_image_release(g,fresh)==UI_WIN_NATIVE_RELEASE_ALREADY_RELEASED);
    puts("NATIVE_RELEASE_STALE_REBIND_REFUSED_OK");
    rc=0;
cleanup:
    if(g) {g->fault_hold_completion=false;ui_gpu_destroy(g);}
    strict_reap_closed();
    unsigned remaining=0;
    for(size_t i=0;i<STRICT_CLOSE_CAP;i++) if(strict_close_slots[i].phase!=UI_WIN_CLOSE_FREE) remaining++;
    printf("CLOSE_SLOTS_REMAINING=%u\n",remaining);
    CoUninitialize();
    return remaining ? 1 : rc;
}
