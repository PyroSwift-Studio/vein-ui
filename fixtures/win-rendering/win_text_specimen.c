// Native Windows DirectWrite + D3D12 text quality & conditional ClearType specimen (#40 Win).
// Compiles cleanly with clang.exe -std=c23 -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes.
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#ifndef COBJMACROS
#define COBJMACROS
#endif
#include <windows.h>
#include <d3d12.h>
#include <dxgi1_6.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "ui_win.h"
#include "dwrite_c.h"

#define REQUIRE(x) do { if (!(x)) { fprintf(stderr, "FAIL line=%d %s\n", __LINE__, #x); exit(1); } } while (0)

enum { W = 360, H = 44, LINE_H = 24, FACE_SANS = 16, FACE_MONO = 4 };
static const char *g_sans_path = "C:\\Windows\\Fonts\\segoeui.ttf";
static const char *g_neutral = "AV fi I1l 0O 012345";
static const char *g_mixed = "AV 中文 אבג";
static const char *g_editable = "Hi 中文 你好";

static const GUID S_IID_IDWriteFactory3 =
    { 0x9A1B41C3u, 0xD3BBu, 0x466Au, { 0x87u, 0xFCu, 0xFEu, 0x67u, 0x55u, 0x6Au, 0x3Bu, 0x65u } };

typedef struct {
    uint8_t *bytes;
    uint32_t w;
    uint32_t h;
    size_t   n;
} Pixels;

static bool close_enough(float a, float b) {
    return isfinite(a) && isfinite(b) && fabsf(a - b) <= 0.05f;
}

static Pixels alloc_pixels(float scale) {
    uint32_t w = (uint32_t)lroundf((float)W * scale);
    uint32_t h = (uint32_t)lroundf((float)H * scale);
    size_t n = (size_t)w * (size_t)h * 4u;
    uint8_t *p = calloc(n, 1u);
    REQUIRE(p != NULL);
    return (Pixels){ .bytes = p, .w = w, .h = h, .n = n };
}

static float measure_str(UiText *t, float scale, uint32_t face, float pt, const char *s) {
    float w = ui_text_measure(t, scale, (const uint8_t *)s, strlen(s), pt, face, NULL, 0u);
    REQUIRE(isfinite(w) && w > 0.0f);
    return w;
}

static void draw_at(
    UiGpu *g, Pixels p, uint32_t face, unsigned pt, const char *text,
    float phase, float shift, unsigned mode
) {
    // mode 0: default clear (22,22,24) + white ink
    // mode 1: opaque black quad + white ink
    // mode 2: translucent white 50% over default clear + white ink
    // mode 3: opaque white quad + black ink
    TextRun tr;
    memset(&tr, 0, sizeof(tr));
    tr.rect = (blood_f32x4){ 8.0f + phase, 4.0f, (float)W - 16.0f, (float)LINE_H };
    tr.shift = (blood_f32x2){ shift, 0.0f };
    tr.byte_off = 0u;
    tr.byte_len = (uint32_t)strlen(text);
    tr.size_milli = (uint16_t)(16u * pt);
    tr.face = (uint8_t)face;
    tr.align = (mode == 3u) ? UI_RUN_ON_LIGHT : UI_RUN_ON_DARK;
    memset(tr.rgba, (mode == 3u) ? 0 : 255, 3u);
    tr.rgba[3] = 255u;

    QuadInst bg;
    memset(&bg, 0, sizeof(bg));
    bg.rect = (blood_f32x4){ 0.0f, 0.0f, (float)W, (float)H };
    if (mode == 1u) {
        bg.fill = ui_f16x4(0.0f, 0.0f, 0.0f, 1.0f);
    } else if (mode == 2u) {
        bg.fill = ui_f16x4(ui_win_srgb_to_lin(80u), ui_win_srgb_to_lin(80u), ui_win_srgb_to_lin(80u), 0.5f);
    } else {
        bg.fill = ui_f16x4(1.0f, 1.0f, 1.0f, 1.0f);
    }
    bool use_bg = (mode > 0u);
    REQUIRE(ui_gpu_render(
        g, use_bg ? &bg : NULL, use_bg ? 1u : 0u,
        NULL, 0u, &tr, 1u, (const uint8_t *)text, strlen(text),
        NULL, 0u, NULL, 0u, NULL, 0u, 0.0f, UI_PRESENT_OFFSCREEN
    ) > 0uLL);
    uint64_t dims = ui_gpu_read_pixels(g, NULL, 0uLL);
    REQUIRE(dims == (((uint64_t)p.w << 32) | (uint64_t)p.h));
    REQUIRE(ui_gpu_read_pixels(g, p.bytes, p.n) == p.n);
}

static void check_grayscale_and_edges(Pixels p_dark, Pixels p_trans, Pixels p_light, unsigned *out_ink, unsigned *out_partial) {
    unsigned ink = 0u, partial = 0u;
    uint8_t bg_b = p_dark.bytes[0], bg_g = p_dark.bytes[1], bg_r = p_dark.bytes[2];
    for (size_t i = 0u; i < p_dark.n; i += 4u) {
        const uint8_t *d = p_dark.bytes + i;
        const uint8_t *t = p_trans.bytes + i;
        const uint8_t *l = p_light.bytes + i;
        // Neutral grayscale invariance:
        // - Opaque black (mode 1) and opaque white (mode 3) must have |R-G| <= 1 and |G-B| <= 1.
        // - Translucent quad over D3D12's (22,22,24) clear (mode 2) inherits at most +2 blue tint from clear.
        REQUIRE(abs((int)d[0] - (int)d[1]) <= 1 && abs((int)d[1] - (int)d[2]) <= 1);
        REQUIRE(abs((int)t[1] - (int)t[2]) <= 1 && abs((int)t[0] - (int)t[1]) <= 2);
        REQUIRE(abs((int)l[0] - (int)l[1]) <= 1 && abs((int)l[1] - (int)l[2]) <= 1);
        REQUIRE(d[3] == 255u && l[3] == 255u);
        if (d[2] > bg_r + 2u || d[1] > bg_g + 2u || d[0] > bg_b + 2u) {
            ink++;
            if (d[2] < 252u) partial++;
        }
    }
    REQUIRE(ink > 35u && partial > 10u);
    *out_ink = ink;
    *out_partial = partial;
}

static void verify_editable_coherence(UiGpu *g, UiGpu *fresh, float scale, Pixels p, Pixels q) {
    UiText *t = ui_gpu_text(g);
    REQUIRE(t != NULL);
    // Measure progressive UTF-8 cluster stops for "Hi 中文 你好":
    // "H"(1) "i"(2) " "(3) "中"(6) "文"(9) " "(10) "你"(13) "好"(16)
    const size_t lens[9] = { 0u, 1u, 2u, 3u, 6u, 9u, 10u, 13u, 16u };
    float pts[9] = { 0.0f };
    for (size_t i = 1u; i < 9u; i++) {
        pts[i] = ui_text_measure(t, scale, (const uint8_t *)g_editable, lens[i], 14.0f, FACE_SANS, NULL, 0u);
        REQUIRE(pts[i] > pts[i - 1u]);
    }
    const char *short_edit = "Hi 中文 i";
    float short_end = ui_text_measure(t, scale, (const uint8_t *)short_edit, strlen(short_edit), 14.0f, FACE_SANS, NULL, 0u);
    REQUIRE(pts[7] > short_end);

    const unsigned modes[3] = { 1u, 2u, 3u };
    for (size_t mi = 0u; mi < 3u; mi++) {
        unsigned mode = modes[mi];
        QuadInst quads[4];
        memset(quads, 0, sizeof(quads));
        quads[0].rect = (blood_f32x4){ 0.0f, 0.0f, (float)W, (float)H };
        if (mode == 1u) quads[0].fill = ui_f16x4(0.0f, 0.0f, 0.0f, 1.0f);
        else if (mode == 2u) quads[0].fill = ui_f16x4(0.25f, 0.25f, 0.25f, 0.5f);
        else quads[0].fill = ui_f16x4(1.0f, 1.0f, 1.0f, 1.0f);

        // Selection highlight ("中文") -> blue
        quads[1].rect = (blood_f32x4){ 8.0f + pts[3], 6.0f, pts[5] - pts[3], 20.0f };
        quads[1].fill = ui_f16x4(0.02f, 0.08f, 0.90f, 1.0f);
        // IME underline ("你好") -> yellow/orange
        quads[2].rect = (blood_f32x4){ 8.0f + pts[6], 26.0f, pts[8] - pts[6], 2.0f };
        quads[2].fill = ui_f16x4(0.95f, 0.70f, 0.0f, 1.0f);
        // Caret after "你" -> green
        quads[3].rect = (blood_f32x4){ 8.0f + pts[7], 6.0f, 2.0f, 18.0f };
        quads[3].fill = ui_f16x4(0.0f, 0.95f, 0.0f, 1.0f);

        TextRun tr;
        memset(&tr, 0, sizeof(tr));
        tr.rect = (blood_f32x4){ 8.0f, 4.0f, (float)W - 16.0f, (float)LINE_H };
        tr.byte_len = (uint32_t)strlen(g_editable);
        tr.size_milli = (uint16_t)(16u * 14u);
        tr.face = FACE_SANS;
        tr.align = (mode == 3u) ? UI_RUN_ON_LIGHT : UI_RUN_ON_DARK;
        memset(tr.rgba, (mode == 3u) ? 0 : 255, 3u);
        tr.rgba[3] = 255u;

        REQUIRE(ui_gpu_render(g, quads, 4u, NULL, 0u, &tr, 1u, (const uint8_t *)g_editable, strlen(g_editable),
                              NULL, 0u, NULL, 0u, NULL, 0u, 0.0f, UI_PRESENT_OFFSCREEN) > 0uLL);
        REQUIRE(ui_gpu_read_pixels(g, p.bytes, p.n) == p.n);

        REQUIRE(ui_gpu_render(fresh, quads, 4u, NULL, 0u, &tr, 1u, (const uint8_t *)g_editable, strlen(g_editable),
                              NULL, 0u, NULL, 0u, NULL, 0u, 0.0f, UI_PRESENT_OFFSCREEN) > 0uLL);
        REQUIRE(ui_gpu_read_pixels(fresh, q.bytes, q.n) == q.n);
        REQUIRE(memcmp(p.bytes, q.bytes, p.n) == 0);

        uint32_t sel_y = (uint32_t)lroundf(scale * 6.5f);
        uint32_t sel_x0 = p.w, sel_x1 = 0u;
        for (uint32_t x = 0u; x < p.w; x++) {
            const uint8_t *px = p.bytes + ((size_t)sel_y * p.w + x) * 4u;
            if (px[0] > px[1] + 40u && px[0] > px[2] + 100u) {
                if (x < sel_x0) sel_x0 = x;
                if (x + 1u > sel_x1) sel_x1 = x + 1u;
            }
        }
        REQUIRE(sel_x0 < sel_x1);
        REQUIRE(fabs((double)sel_x0 - scale * (8.0 + pts[3])) <= 2.0 && fabs((double)sel_x1 - scale * (8.0 + pts[5])) <= 2.0);

        uint32_t ul_y = (uint32_t)lroundf(scale * 26.5f);
        uint32_t ul_x0 = p.w, ul_x1 = 0u;
        for (uint32_t x = 0u; x < p.w; x++) {
            const uint8_t *px = p.bytes + ((size_t)ul_y * p.w + x) * 4u;
            if (px[2] > px[0] + 100u && px[1] > px[0] + 80u) {
                if (x < ul_x0) ul_x0 = x;
                if (x + 1u > ul_x1) ul_x1 = x + 1u;
            }
        }
        REQUIRE(ul_x0 < ul_x1);
        REQUIRE(fabs((double)ul_x0 - scale * (8.0 + pts[6])) <= 2.0 && fabs((double)ul_x1 - scale * (8.0 + pts[8])) <= 2.0);

        uint32_t cy = (uint32_t)lroundf(scale * 6.5f);
        uint32_t cx0 = p.w, cx1 = 0u;
        for (uint32_t x = 0u; x < p.w; x++) {
            const uint8_t *px = p.bytes + ((size_t)cy * p.w + x) * 4u;
            if (px[1] > px[2] + 100u && px[1] > px[0] + 100u) {
                if (x < cx0) cx0 = x;
                if (x + 1u > cx1) cx1 = x + 1u;
            }
        }
        REQUIRE(cx0 < cx1);
        REQUIRE(fabs((double)cx0 - scale * (8.0 + pts[7])) <= 2.0 && fabs((double)cx1 - scale * (8.0 + pts[7] + 2.0f)) <= 2.0);
        printf("EDITABLE_COHERENCE scale=%.2f mode=%u adv=%.5f sel_px=%u..%u ul_px=%u..%u caret_px=%u..%u fresh_equal=1\n",
               scale, mode, pts[8], sel_x0, sel_x1, ul_x0, ul_x1, cx0, cx1);
    }
}

static void check_directwrite_cleartype_specimen(void) {
    UINT fs = 0u, fst = 0u, fso = 0u;
    (void)SystemParametersInfoW(SPI_GETFONTSMOOTHING, 0u, &fs, 0u);
    (void)SystemParametersInfoW(SPI_GETFONTSMOOTHINGTYPE, 0u, &fst, 0u);
    (void)SystemParametersInfoW(SPI_GETFONTSMOOTHINGORIENTATION, 0u, &fso, 0u);

    IDWriteFactory3 *fac = NULL;
    REQUIRE(SUCCEEDED(DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, &S_IID_IDWriteFactory3, (IUnknown **)&fac)) && fac);
    IDWriteFontCollection *sys_col = NULL;
    REQUIRE(SUCCEEDED(fac->lpVtbl->GetSystemFontCollection(fac, &sys_col, FALSE)) && sys_col);
    UINT32 idx = 0u;
    BOOL exists = FALSE;
    REQUIRE(SUCCEEDED(sys_col->lpVtbl->FindFamilyName(sys_col, L"Segoe UI", &idx, &exists)) && exists);
    IDWriteFontFamily *ff = NULL;
    REQUIRE(SUCCEEDED(sys_col->lpVtbl->GetFontFamily(sys_col, idx, &ff)) && ff);
    IDWriteFont *font = NULL;
    REQUIRE(SUCCEEDED(ff->lpVtbl->GetFirstMatchingFont(ff, DWRITE_FONT_WEIGHT_REGULAR, DWRITE_FONT_STRETCH_NORMAL, DWRITE_FONT_STYLE_NORMAL, &font)) && font);
    IDWriteFontFace *face = NULL;
    REQUIRE(SUCCEEDED(font->lpVtbl->CreateFontFace(font, &face)) && face);

    UINT32 cp = 'e';
    UINT16 gid = 0u;
    REQUIRE(SUCCEEDED(face->lpVtbl->GetGlyphIndices(face, &cp, 1u, &gid)) && gid != 0u);
    FLOAT adv = 0.0f;
    DWRITE_GLYPH_OFFSET off = { 0.0f, 0.0f };
    DWRITE_GLYPH_RUN gr = {
        .fontFace = face,
        .fontEmSize = 14.0f,
        .glyphCount = 1u,
        .glyphIndices = &gid,
        .glyphAdvances = &adv,
        .glyphOffsets = &off,
        .isSideways = FALSE,
        .bidiLevel = 0u,
    };

    // 1. DirectWrite ClearType 3x1 RGB mask on opaque 1:1 target
    IDWriteGlyphRunAnalysis *ct_an = NULL;
    REQUIRE(SUCCEEDED(fac->lpVtbl->CreateGlyphRunAnalysis(
        fac, &gr, NULL,
        DWRITE_RENDERING_MODE1_NATURAL_SYMMETRIC, DWRITE_MEASURING_MODE_NATURAL,
        DWRITE_GRID_FIT_MODE_ENABLED, DWRITE_TEXT_ANTIALIAS_MODE_CLEARTYPE,
        0.0f, 0.0f, &ct_an
    )) && ct_an);
    RECT ct_rc = { 0 };
    REQUIRE(SUCCEEDED(ct_an->lpVtbl->GetAlphaTextureBounds(ct_an, DWRITE_TEXTURE_CLEARTYPE_3x1, &ct_rc)));
    uint32_t ct_w = (uint32_t)(ct_rc.right - ct_rc.left);
    uint32_t ct_h = (uint32_t)(ct_rc.bottom - ct_rc.top);
    REQUIRE(ct_w > 0u && ct_h > 0u);
    uint8_t *ct_buf = calloc((size_t)ct_w * ct_h * 3u, 1u);
    REQUIRE(ct_buf != NULL);
    REQUIRE(SUCCEEDED(ct_an->lpVtbl->CreateAlphaTexture(ct_an, DWRITE_TEXTURE_CLEARTYPE_3x1, &ct_rc, ct_buf, ct_w * ct_h * 3u)));

    unsigned subpixel_diff_px = 0u;
    for (uint32_t i = 0u; i < ct_w * ct_h; i++) {
        uint8_t r = ct_buf[i * 3u + 0u];
        uint8_t g = ct_buf[i * 3u + 1u];
        uint8_t b = ct_buf[i * 3u + 2u];
        if (abs((int)r - (int)g) > 4 || abs((int)g - (int)b) > 4 || abs((int)r - (int)b) > 4) {
            subpixel_diff_px++;
        }
    }
    REQUIRE(subpixel_diff_px > 4u);

    // 2. DirectWrite Grayscale 1x1 mask (used by Blood text_win.c + R8_UNORM D3D12 atlas)
    IDWriteGlyphRunAnalysis *gs_an = NULL;
    REQUIRE(SUCCEEDED(fac->lpVtbl->CreateGlyphRunAnalysis(
        fac, &gr, NULL,
        DWRITE_RENDERING_MODE1_NATURAL_SYMMETRIC, DWRITE_MEASURING_MODE_NATURAL,
        DWRITE_GRID_FIT_MODE_ENABLED, DWRITE_TEXT_ANTIALIAS_MODE_GRAYSCALE,
        0.0f, 0.0f, &gs_an
    )) && gs_an);
    RECT gs_rc = { 0 };
    REQUIRE(SUCCEEDED(gs_an->lpVtbl->GetAlphaTextureBounds(gs_an, DWRITE_TEXTURE_ALIASED_1x1, &gs_rc)));
    uint32_t gs_w = (uint32_t)(gs_rc.right - gs_rc.left);
    uint32_t gs_h = (uint32_t)(gs_rc.bottom - gs_rc.top);
    REQUIRE(gs_w > 0u && gs_h > 0u);
    uint8_t *gs_buf = calloc((size_t)gs_w * gs_h, 1u);
    REQUIRE(gs_buf != NULL);
    REQUIRE(SUCCEEDED(gs_an->lpVtbl->CreateAlphaTexture(gs_an, DWRITE_TEXTURE_ALIASED_1x1, &gs_rc, gs_buf, gs_w * gs_h)));
    unsigned gs_partial = 0u;
    for (uint32_t i = 0u; i < gs_w * gs_h; i++) {
        if (gs_buf[i] > 0u && gs_buf[i] < 255u) gs_partial++;
    }
    REQUIRE(gs_partial > 4u);

    printf("DWRITE_CLEARTYPE_SPECIMEN os_smoothing=%u type=%u orient=%s ct_3x1_wh=%ux%u subpixel_diff_px=%u gs_1x1_wh=%ux%u gs_partial=%u d3d12_glyph_pso=R8_GRAYSCALE_ONLY\n",
           fs, fst, (fso == 1u ? "RGB" : (fso == 0u ? "BGR" : "OTHER")),
           ct_w, ct_h, subpixel_diff_px, gs_w, gs_h, gs_partial);

    free(gs_buf);
    free(ct_buf);
    gs_an->lpVtbl->Release(gs_an);
    ct_an->lpVtbl->Release(ct_an);
    face->lpVtbl->Release(face);
    font->lpVtbl->Release(font);
    sys_col->lpVtbl->Release(sys_col);
    fac->lpVtbl->Release(fac);
}

static void run_backend(const char *out_dir, bool prefer_warp) {
    const char *tag = prefer_warp ? "WARP" : "HW";
    UiWinSurface surf = { .kind = UI_WIN_SURFACE_HEADLESS, .hwnd = NULL, .prefer_warp = prefer_warp };
    UiGpu *g = ui_gpu_create(&surf, W, H, 1.0f);
    REQUIRE(g != NULL);
    REQUIRE(ui_gpu_is_warp(g) == prefer_warp);
    REQUIRE(ui_gpu_register_face(g, FACE_SANS, (const uint8_t *)g_sans_path, strlen(g_sans_path), 0u));

    UiText *t = ui_gpu_text(g);
    REQUIRE(t != NULL);

    float first_w[2][3] = { { 0.0f } };
    float first_fm[2][3][4];
    memset(first_fm, 0, sizeof(first_fm));

    const float scales[4] = { 1.0f, 1.25f, 2.0f, 1.0f };
    for (size_t k = 0u; k < 4u; k++) {
        float sc = scales[k];
        REQUIRE(ui_gpu_resize(g, W, H, sc));
        UiGpu *fresh = ui_gpu_create(&surf, W, H, sc);
        REQUIRE(fresh != NULL);
        REQUIRE(ui_gpu_register_face(fresh, FACE_SANS, (const uint8_t *)g_sans_path, strlen(g_sans_path), 0u));
        UiText *tf = ui_gpu_text(fresh);

        Pixels p_dark = alloc_pixels(sc);
        Pixels p_fresh = alloc_pixels(sc);
        Pixels p_trans = alloc_pixels(sc);
        Pixels p_light = alloc_pixels(sc);

        unsigned prior_ink[2] = { 0u, 0u };
        for (size_t f = 0u; f < 2u; f++) {
            uint32_t face = f ? FACE_MONO : FACE_SANS;
            for (size_t n = 0u; n < 3u; n++) {
                unsigned pt = 12u + 2u * (unsigned)n;
                float mw = measure_str(t, sc, face, (float)pt, g_mixed);
                float fw = measure_str(tf, sc, face, (float)pt, g_mixed);
                REQUIRE(close_enough(mw, fw));
                float fm[4] = { 0.0f }, fmf[4] = { 0.0f };
                REQUIRE(ui_text_font_metrics(t, (float)pt, face, fm));
                REQUIRE(ui_text_font_metrics(tf, (float)pt, face, fmf));
                for (size_t j = 0u; j < 4u; j++) REQUIRE(close_enough(fm[j], fmf[j]));
                if (k == 0u) {
                    first_w[f][n] = mw;
                    memcpy(first_fm[f][n], fm, sizeof(fm));
                } else {
                    REQUIRE(close_enough(first_w[f][n], mw));
                    for (size_t j = 0u; j < 4u; j++) REQUIRE(close_enough(first_fm[f][n][j], fm[j]));
                }

                draw_at(g, p_dark, face, pt, g_neutral, 0.0f, 0.0f, 1u);
                draw_at(fresh, p_fresh, face, pt, g_neutral, 0.0f, 0.0f, 1u);
                REQUIRE(memcmp(p_dark.bytes, p_fresh.bytes, p_dark.n) == 0);

                uint64_t hits0 = 0uLL, miss0 = 0uLL, hits1 = 0uLL, miss1 = 0uLL;
                ui_text_shape_stats(t, &hits0, &miss0);
                draw_at(g, p_trans, face, pt, g_neutral, 0.0f, 0.0f, 2u);
                draw_at(g, p_light, face, pt, g_neutral, 0.0f, 0.0f, 3u);
                ui_text_shape_stats(t, &hits1, &miss1);
                REQUIRE(miss1 == miss0 && hits1 >= hits0 + 2uLL);

                unsigned ink = 0u, partial = 0u;
                check_grayscale_and_edges(p_dark, p_trans, p_light, &ink, &partial);
                REQUIRE(ink > prior_ink[f]);
                prior_ink[f] = ink;

                // Mixed Latin + CJK + RTL draw determinism
                draw_at(g, p_dark, face, pt, g_mixed, 0.0f, 0.0f, 0u);
                draw_at(fresh, p_fresh, face, pt, g_mixed, 0.0f, 0.0f, 0u);
                REQUIRE(memcmp(p_dark.bytes, p_fresh.bytes, p_dark.n) == 0);

                printf("TEXT_RASTER backend=%s scale=%.2f face=%u pt=%u size=%ux%u ink=%u alpha_edges=%u fresh_equal=1 gray_fringe=0\n",
                       tag, sc, face, pt, p_dark.w, p_dark.h, ink, partial);
            }
        }

        // Quarter-pixel subbin phase distinctness + fresh match
        draw_at(g, p_dark, FACE_MONO, 14u, "Z", 0.0f, 0.0f, 0u);
        draw_at(g, p_trans, FACE_MONO, 14u, "Z", 0.25f / sc, 0.0f, 0u);
        draw_at(fresh, p_fresh, FACE_MONO, 14u, "Z", 0.25f / sc, 0.0f, 0u);
        REQUIRE(memcmp(p_trans.bytes, p_fresh.bytes, p_trans.n) == 0);
        REQUIRE(memcmp(p_dark.bytes, p_trans.bytes, p_dark.n) != 0);

        // Editable selection / IME underline / caret coherence
        verify_editable_coherence(g, fresh, sc, p_dark, p_fresh);

        // Save representative mixed specimen PNG
        draw_at(g, p_dark, FACE_SANS, 16u, g_mixed, 0.0f, 0.0f, 0u);
        char png_path[512];
        snprintf(png_path, sizeof(png_path), "%s\\win_text_%s_%.2f.png", out_dir, prefer_warp ? "warp" : "hw", sc);
        REQUIRE(ui_gpu_save_png(g, png_path));

        free(p_dark.bytes);
        free(p_fresh.bytes);
        free(p_trans.bytes);
        free(p_light.bytes);
        ui_gpu_destroy(fresh);
    }

    printf("TEXT_SPECIMEN_BACKEND_OK backend=%s\n", tag);
    ui_gpu_destroy(g);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <out_dir>\n", argv[0]);
        return 2;
    }
    setvbuf(stdout, NULL, _IONBF, 0u);
    check_directwrite_cleartype_specimen();
    run_backend(argv[1], false);
    run_backend(argv[1], true);
    printf("WIN_TEXT_SPECIMEN_OK\n");
    return 0;
}
