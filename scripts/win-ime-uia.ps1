# Network-free Windows DirectWrite/IMM32 IME, COM UIA + NVDA gate (#10, #14)
param(
    [string]$Pin = (Join-Path $env:USERPROFILE "vein-pin"),
    [string]$Work = ""
)

$ErrorActionPreference = "Stop"
$Repo = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$PinDir = (Resolve-Path $Pin).Path

$ExpectedSource = "0d07ddcf89721ce27cff19f8a346029fc0f28937"
$ExpectedUiTree = "7111e3714d6d4dee768ee731dde412490493e1c9"
$BloodExe = Join-Path $PinDir "tc\bin\blood.exe"
$StdStore = Join-Path $PinDir "tc\share\blood\std-store"
$PinSource = Join-Path $PinDir "source"
$ClangExe = "C:\Program Files\LLVM\bin\clang.exe"
$VcVars = "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
$NvdaExe = "C:\Program Files\NVDA\nvda.exe"

if (-not (Test-Path $BloodExe)) { throw "Missing blood.exe at $BloodExe" }
if (-not (Test-Path $StdStore)) { throw "Missing std-store at $StdStore" }
if (-not (Test-Path $PinSource)) { throw "Missing pin source at $PinSource" }
if (-not (Test-Path $ClangExe)) { throw "Missing clang.exe at $ClangExe" }
if (-not (Test-Path $VcVars)) { throw "Missing vcvars64.bat at $VcVars" }
if (-not (Test-Path $NvdaExe)) { throw "Missing nvda.exe at $NvdaExe" }

$HeadSha = (git -C $PinSource rev-parse HEAD).Trim()
if ($HeadSha -ne $ExpectedSource) { throw "Pin source HEAD $HeadSha != $ExpectedSource" }
$UiTreeSha = (git -C $PinSource rev-parse "$ExpectedSource`:pkg/ui").Trim()
if ($UiTreeSha -ne $ExpectedUiTree) { throw "Pin pkg/ui tree $UiTreeSha != $ExpectedUiTree" }

# Portability guard: engine/*.blood must remain 100% host-agnostic.
$BadRefs = Select-String -Path (Join-Path $Repo "engine\*.blood") -Pattern 'ui\.Window|ui\.WindowHost|WinReceiptHost|vein_host_win|blood_ui_win_|MacReceiptHost|vein_host_mac|blood_mac_'
if ($BadRefs) {
    $BadRefs | Format-Table -AutoSize
    throw "FAIL: engine/*.blood must remain 100% portable without Window/Win/Mac host references"
}

$WorkRoot = if (-not [string]::IsNullOrWhiteSpace($Work)) { Join-Path $Work "build" } else { Join-Path $Repo "build" }
New-Item -ItemType Directory -Force -Path $WorkRoot | Out-Null
$Stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$Out = Join-Path $WorkRoot "win-ime-uia-$Stamp"
$Ws = Join-Path $Out "ws"
New-Item -ItemType Directory -Force -Path $Ws | Out-Null
Write-Host "Evidence directory: $Out"

# Stage disposable Blood 0d07ddc archive without touching $PinDir\source in place.
$SrcTar = Join-Path $Out "src.tar"
git -C $PinSource archive --format=tar -o $SrcTar $ExpectedSource pkg/ui pkg/abi pkg/verify
if ($LASTEXITCODE -ne 0) { throw "git archive failed" }
tar -xf $SrcTar -C $Ws
if ($LASTEXITCODE -ne 0) { throw "tar extract failed" }
Remove-Item -Force $SrcTar

function Apply-VerifiedPatch {
    param([string]$PatchName)
    $BeforeFile = Join-Path $Repo "patches\blood-v0.0.22-$PatchName.before.sha256"
    $AfterFile = Join-Path $Repo "patches\blood-v0.0.22-$PatchName.after.sha256"
    $PatchFile = Join-Path $Repo "patches\blood-v0.0.22-$PatchName.patch"

    foreach ($line in (Get-Content $BeforeFile)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $parts = $line.Trim() -split '\s+', 2
        $want = $parts[0].ToLowerInvariant()
        $rel = $parts[1] -replace '/', '\'
        $got = (Get-FileHash -Algorithm SHA256 (Join-Path $Ws $rel)).Hash.ToLowerInvariant()
        if ($got -ne $want) { throw "Before-SHA mismatch on $rel ($PatchName): $got != $want" }
    }
    git -C $Ws apply --check $PatchFile
    if ($LASTEXITCODE -ne 0) { throw "git apply --check failed for $PatchName" }
    git -C $Ws apply $PatchFile
    if ($LASTEXITCODE -ne 0) { throw "git apply failed for $PatchName" }
    foreach ($line in (Get-Content $AfterFile)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $parts = $line.Trim() -split '\s+', 2
        $want = $parts[0].ToLowerInvariant()
        $rel = $parts[1] -replace '/', '\'
        $got = (Get-FileHash -Algorithm SHA256 (Join-Path $Ws $rel)).Hash.ToLowerInvariant()
        if ($got -ne $want) { throw "After-SHA mismatch on $rel ($PatchName): $got != $want" }
    }
    Write-Host "Staged patch $PatchName cleanly."
}

# Portable patches + win-host + win-uia-ime (strictly isolated from stage-mac-* / stage-linux-*)
foreach ($p in @("flow", "anchors", "planned-grid", "composite", "environment", "wheel-residual", "win-host", "win-present-witness", "win-uia-ime", "win-input-authority")) {
    Apply-VerifiedPatch -PatchName $p
}

Copy-Item -Recurse -Force (Join-Path $Repo "engine") (Join-Path $Ws "engine")
Copy-Item -Recurse -Force (Join-Path $Repo "host_win") (Join-Path $Ws "host_win")
New-Item -ItemType Directory -Force -Path (Join-Path $Ws "fixtures") | Out-Null
Copy-Item -Recurse -Force (Join-Path $Repo "fixtures\win-ime-uia") (Join-Path $Ws "fixtures\win-ime-uia")

$NativeDir = Join-Path $Ws "fixtures\win-ime-uia-native"
New-Item -ItemType Directory -Force -Path $NativeDir | Out-Null
Copy-Item -Force (Join-Path $Repo "fixtures\win-ime-uia\native_main.blood.txt") (Join-Path $NativeDir "native_main.blood")
$Utf8NoBom = New-Object System.Text.UTF8Encoding $false

$NativePkg = @'
Package {
    name: "vein_win_ime_uia_native"
    version: "0.1.0"
    entry: "vein_win_ime_uia_native.main"
    caps: [.Stdio, .Env, .Clock]
    deps: [
        Dep { name: "ui", allow_ffi: true },
        Dep { name: "ui.authority" },
        Dep { name: "ui.tokens" },
        Dep { name: "vein_ui_engine" },
        Dep { name: "vein_host_win", allow_ffi: true },
    ]
}
'@
[System.IO.File]::WriteAllText((Join-Path $NativeDir "package.blood"), $NativePkg, $Utf8NoBom)

$WorkspaceBlood = @'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_win", "fixtures/win-ime-uia", "fixtures/win-ime-uia-native"] }
'@
[System.IO.File]::WriteAllText((Join-Path $Ws "workspace.blood"), $WorkspaceBlood, $Utf8NoBom)

$ProbeCSrc = Join-Path $Out "win_ime_uia_probe.c"
$ProbeCBody = @'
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
#include <imm.h>
#include <objbase.h>
#include <oleauto.h>
#define __UIA_OtherConstants_MODULE_DEFINED__
#include <uiautomationcore.h>
#include <uiautomationclient.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "ui_host_abi.h"
#include "ui_win.h"

#define P_UIA_InvokePatternId               10000
#define P_UIA_ValuePatternId                10002
#define P_UIA_RangeValuePatternId           10003
#define P_UIA_SelectionItemPatternId        10010
#define P_UIA_TogglePatternId               10015
#define P_UIA_ControlTypePropertyId         30003
#define P_UIA_LocalizedControlTypePropertyId 30004
#define P_UIA_NamePropertyId                30005
#define P_UIA_RangeValueValuePropertyId     30047
#define P_UIA_RangeValueMinimumPropertyId   30049
#define P_UIA_RangeValueMaximumPropertyId   30050
#define P_UIA_SelectionItemIsSelectedPropertyId 30079
#define P_UIA_ToggleStatePropertyId         30086
#define P_UIA_EditControlTypeId             50004
#define P_UIA_CheckBoxControlTypeId         50002
#define P_UIA_RadioButtonControlTypeId      50013
#define P_UIA_SliderControlTypeId           50015
#define P_UIA_TabControlTypeId              50018
#define P_UIA_TabItemControlTypeId          50019
#define P_UIA_TextControlTypeId             50020
#define P_UIA_E_ELEMENTNOTENABLED           ((HRESULT)0x80040200L)
#define P_UIA_E_ELEMENTNOTAVAILABLE         ((HRESULT)0x80040201L)

static const GUID P_IID_Fragment =
    { 0xF7063DA8u, 0x8359u, 0x439Cu, { 0x92u, 0x97u, 0xBBu, 0xC5u, 0x29u, 0x9Au, 0x7Du, 0x87u } };
static const GUID P_IID_Simple =
    { 0xD6DD68D1u, 0x86FDu, 0x4332u, { 0x86u, 0x66u, 0x9Au, 0xBEu, 0xDEu, 0xA2u, 0xD2u, 0x4Cu } };
static const GUID P_IID_Toggle =
    { 0x56D00BD0u, 0xC4F4u, 0x433Cu, { 0xA8u, 0x36u, 0x1Au, 0x52u, 0xA5u, 0x7Eu, 0x08u, 0x92u } };
static const GUID P_IID_RangeValue =
    { 0x36DC7AEFu, 0x33E6u, 0x4691u, { 0xAFu, 0xE1u, 0x2Bu, 0xE7u, 0x27u, 0x4Bu, 0x3Du, 0x33u } };
static const GUID P_IID_SelectionItem =
    { 0x2ACAD808u, 0xB2D4u, 0x452Du, { 0xA4u, 0x07u, 0x91u, 0xFFu, 0x1Au, 0xD1u, 0x67u, 0xB2u } };
static const GUID P_IID_Value =
    { 0xC7935180u, 0x6FB3u, 0x4201u, { 0xB1u, 0x74u, 0x7Du, 0xF7u, 0x3Au, 0xDBu, 0xF6u, 0x4Au } };
static const GUID P_CLSID_CUIAutomation =
    { 0xFF48DBA4u, 0x60EFu, 0x4201u, { 0xAAu, 0x87u, 0x54u, 0x10u, 0x3Eu, 0xEFu, 0x59u, 0x4Eu } };
static const GUID P_IID_IUIAutomation =
    { 0x30CBE57Du, 0xD9D0u, 0x452Au, { 0xABu, 0x13u, 0x7Au, 0xC5u, 0xACu, 0x48u, 0x25u, 0xEEu } };
static const GUID P_IID_IUIAutomationToggle =
    { 0x94CF8058u, 0x9B8Du, 0x4AB9u, { 0x8Bu, 0xFDu, 0x4Cu, 0xD0u, 0xA3u, 0x3Cu, 0x8Cu, 0x70u } };
static const GUID P_IID_IUIAutomationRangeValue =
    { 0x59213F4Fu, 0x7346u, 0x49E5u, { 0xB1u, 0x20u, 0x80u, 0x55u, 0x59u, 0x87u, 0xA1u, 0x48u } };

static uint16_t pack_comp(uint8_t cr, uint8_t chk) {
    return (uint16_t)((cr & 0x0Fu) | ((chk & 0x03u) << 4u));
}

static uint64_t unpack_id(HostEvent e) {
    return ((uint64_t)(uint32_t)e.a) | (((uint64_t)(uint32_t)e.b) << 32u);
}

static LONG get_i4_prop(IRawElementProviderSimple *s, PROPERTYID pid) {
    VARIANT v; VariantInit(&v);
    LONG out = -1;
    if (SUCCEEDED(s->lpVtbl->GetPropertyValue(s, pid, &v)) && v.vt == VT_I4) out = v.lVal;
    VariantClear(&v);
    return out;
}

int main(int argc, char **argv) {
    bool check_clients = (argc > 1 && strcmp(argv[1], "--check-clients") == 0);
    if (check_clients) {
        HMODULE m = LoadLibraryW(L"uiautomationcore.dll");
        typedef BOOL (WINAPI *PFN_Clients)(void);
        PFN_Clients fn = m ? (PFN_Clients)(void *)GetProcAddress(m, "UiaClientsAreListening") : NULL;
        BOOL listening = fn ? fn() : FALSE;
        printf("UIA_CLIENTS_LISTENING=%d\n", listening ? 1 : 0);
        return listening ? 0 : 1;
    }
    if (argc > 1 && strcmp(argv[1], "--attach-live") == 0) {
        if (FAILED(CoInitializeEx(NULL, COINIT_MULTITHREADED))) return 31;
        HWND target = NULL;
        for (int w = 0; w < 40; w++) {
            target = FindWindowW(NULL, L"Vein NVDA UIA Live Test");
            if (target) break;
            Sleep(150);
        }
        if (!target) { CoUninitialize(); fprintf(stderr, "FindWindowW failed\n"); return 32; }
        IUIAutomation *uia = NULL;
        HRESULT hr = CoCreateInstance(&P_CLSID_CUIAutomation, NULL, CLSCTX_INPROC_SERVER, &P_IID_IUIAutomation, (void **)&uia);
        if (FAILED(hr) || !uia) { CoUninitialize(); fprintf(stderr, "CoCreateInstance UIA failed 0x%lx\n", hr); return 33; }
        IUIAutomationElement *root = NULL;
        hr = uia->lpVtbl->ElementFromHandle(uia, (UIA_HWND)target, &root);
        if (FAILED(hr) || !root) { uia->lpVtbl->Release(uia); CoUninitialize(); fprintf(stderr, "ElementFromHandle failed 0x%lx\n", hr); return 34; }
        IUIAutomationCondition *true_cond = NULL;
        int count = 0;
        bool saw_chk = false, saw_rng = false, invoked_chk = false, invoked_rng = false;
        HRESULT find_hr = E_FAIL;
        if (SUCCEEDED(uia->lpVtbl->CreateTrueCondition(uia, &true_cond)) && true_cond) {
            for (int attempt = 0; attempt < 25; attempt++) {
                IUIAutomationElementArray *arr = NULL;
                count = 0;
                find_hr = root->lpVtbl->FindAll(root, TreeScope_Subtree, true_cond, &arr);
                if (SUCCEEDED(find_hr) && arr) {
                    (void)arr->lpVtbl->get_Length(arr, &count);
                    if (count >= 10) {
                        for (int i = 0; i < count; i++) {
                            IUIAutomationElement *el = NULL;
                            if (SUCCEEDED(arr->lpVtbl->GetElement(arr, i, &el)) && el) {
                                BSTR nm = NULL;
                                CONTROLTYPEID ct = 0;
                                (void)el->lpVtbl->get_CurrentName(el, &nm);
                                (void)el->lpVtbl->get_CurrentControlType(el, &ct);
                                if (nm && wcscmp(nm, L"High Contrast") == 0 && ct == P_UIA_CheckBoxControlTypeId) {
                                    saw_chk = true;
                                    IUnknown *pat = NULL;
                                    if (SUCCEEDED(el->lpVtbl->GetCurrentPattern(el, P_UIA_TogglePatternId, &pat)) && pat) {
                                        IUIAutomationTogglePattern *tp = NULL;
                                        if (SUCCEEDED(pat->lpVtbl->QueryInterface(pat, &P_IID_IUIAutomationToggle, (void **)&tp)) && tp) {
                                            if (SUCCEEDED(tp->lpVtbl->Toggle(tp))) invoked_chk = true;
                                            tp->lpVtbl->Release(tp);
                                        }
                                        pat->lpVtbl->Release(pat);
                                    }
                                }
                                if (nm && wcscmp(nm, L"Zoom") == 0 && ct == P_UIA_SliderControlTypeId) {
                                    saw_rng = true;
                                    IUnknown *pat = NULL;
                                    if (SUCCEEDED(el->lpVtbl->GetCurrentPattern(el, P_UIA_RangeValuePatternId, &pat)) && pat) {
                                        IUIAutomationRangeValuePattern *rp = NULL;
                                        if (SUCCEEDED(pat->lpVtbl->QueryInterface(pat, &P_IID_IUIAutomationRangeValue, (void **)&rp)) && rp) {
                                            if (SUCCEEDED(rp->lpVtbl->SetValue(rp, 6.0))) invoked_rng = true;
                                            rp->lpVtbl->Release(rp);
                                        }
                                        pat->lpVtbl->Release(pat);
                                    }
                                }
                                if (nm) SysFreeString(nm);
                                el->lpVtbl->Release(el);
                            }
                        }
                        arr->lpVtbl->Release(arr);
                        break;
                    }
                    arr->lpVtbl->Release(arr);
                }
                Sleep(150);
            }
            true_cond->lpVtbl->Release(true_cond);
        }
        root->lpVtbl->Release(root);
        uia->lpVtbl->Release(uia);
        CoUninitialize();
        printf("UIA_OUTPROC_ATTACH hr=0x%08lx count=%d chk=%d/%d rng=%d/%d\n",
               (unsigned long)find_hr, count, saw_chk, invoked_chk, saw_rng, invoked_rng);
        return (count >= 10 && saw_chk && invoked_chk && saw_rng && invoked_rng) ? 0 : 35;
    }

    static const uint8_t title[] = "Vein Win C Probe";
    uint64_t host = blood_ui_open(480uLL, 340uLL, title, sizeof(title) - 1u, UI_WINDOW_STANDARD | UI_WINDOW_SCALE_1X);
    if (host == 0uLL) { fprintf(stderr, "blood_ui_open failed\n"); return 2; }
    HWND hwnd = (HWND)ui_win_hwnd_for_host(host);
    if (!hwnd) { blood_ui_close(host); fprintf(stderr, "missing hwnd\n"); return 3; }

    // 1. IMM32 candidate positioning + DPI/ui_scale toggle + WM_CHAR UTF-16 surrogate pair
    UiImeCursor cur = { .x = 64.0f, .y = 28.0f, .w = 2.0f, .h = 18.0f, .sel_start = 2u, .sel_end = 2u, .active = 1u, .pad = 0u };
    if (blood_ui_set_ime_cursor(host, &cur, 1uLL) != 1uLL) { blood_ui_close(host); return 4; }
    SendMessageW(hwnd, WM_IME_STARTCOMPOSITION, 0, 0);
    HIMC himc = ImmGetContext(hwnd);
    if (!himc) { blood_ui_close(host); fprintf(stderr, "ImmGetContext failed\n"); return 5; }
    COMPOSITIONFORM cf1 = { 0 };
    CANDIDATEFORM cand1 = { 0 };
    cand1.dwIndex = 0u;
    bool cf1_ok = ImmGetCompositionWindow(himc, &cf1) && ImmGetCandidateWindow(himc, 0u, &cand1);
    ImmReleaseContext(hwnd, himc);
    if (!cf1_ok) { blood_ui_close(host); fprintf(stderr, "ImmGetCompositionWindow failed\n"); return 6; }

    // Toggle UI scale to 1.5x and confirm IMM32 composition/candidate coordinates rescale immediately.
    if (blood_ui_set_ui_scale(host, 1500uLL) != 1uLL) { blood_ui_close(host); return 7; }
    himc = ImmGetContext(hwnd);
    COMPOSITIONFORM cf2 = { 0 };
    CANDIDATEFORM cand2 = { 0 };
    cand2.dwIndex = 0u;
    bool cf2_ok = himc && ImmGetCompositionWindow(himc, &cf2) && ImmGetCandidateWindow(himc, 0u, &cand2);
    if (himc) ImmReleaseContext(hwnd, himc);
    if (!cf2_ok || cf2.ptCurrentPos.x <= cf1.ptCurrentPos.x || cf2.ptCurrentPos.y <= cf1.ptCurrentPos.y ||
        cand2.rcArea.bottom <= cand1.rcArea.bottom) {
        blood_ui_close(host);
        fprintf(stderr, "IMM32 scale failed: (%ld,%ld)->(%ld,%ld)\n",
                cf1.ptCurrentPos.x, cf1.ptCurrentPos.y, cf2.ptCurrentPos.x, cf2.ptCurrentPos.y);
        return 8;
    }
    (void)blood_ui_set_ui_scale(host, 1000uLL);
    SendMessageW(hwnd, WM_IME_ENDCOMPOSITION, 0, 0);

    // Send UTF-16 surrogate pair U+1F600 (0xD83D + 0xDE00) via WM_CHAR
    SendMessageW(hwnd, WM_CHAR, (WPARAM)0xD83Du, 0);
    SendMessageW(hwnd, WM_CHAR, (WPARAM)0xDE00u, 0);
    HostEvent evs[16];
    memset(evs, 0, sizeof(evs));
    uint64_t n = blood_ui_poll(host, 10uLL, evs, 16uLL);
    bool saw_surrogate = false;
    for (uint64_t i = 0uLL; i < n; i++) {
        if (evs[i].kind == 8u /* EV_TEXT */ && evs[i].b == 0x1F600) saw_surrogate = true;
    }
    if (!saw_surrogate) { blood_ui_close(host); fprintf(stderr, "missing surrogate EV_TEXT\n"); return 9; }

    // 2. COM UIA composite roles & patterns + WM_GETOBJECT check
    const char *pool = "RootGeneralProfileAdaHigh ContrastZoom4|0|10|2RadioOptLockedAlertMsg";
    // Offsets:
    // "Root"          [0..4)
    // "General"       [4..11)
    // "Profile"       [11..18)
    // "Ada"           [18..21)
    // "High Contrast" [21..34)
    // "Zoom"          [34..38)
    // "4|0|10|2"      [38..46)
    // "RadioOpt"      [46..54)
    // "Locked"        [54..60)
    // "AlertMsg"      [60..68)
    UiA11yNode nodes[9] = {
        { .id = 1uLL, .parent = 0uLL, .x = 0.0f, .y = 0.0f, .w = 480.0f, .h = 340.0f,
          .label_at = 0u, .label_len = 4u, .role = UI_A11Y_ROLE_GROUP, .reserved = 0u },
        { .id = 2uLL, .parent = 1uLL, .x = 10.0f, .y = 10.0f, .w = 200.0f, .h = 30.0f,
          .role = UI_A11Y_ROLE_GROUP, .reserved = pack_comp(UI_WIN_A11Y_COMP_TAB_LIST, UI_WIN_A11Y_CHECK_UNSET) },
        { .id = 3uLL, .parent = 2uLL, .x = 0.0f, .y = 0.0f, .w = 90.0f, .h = 28.0f,
          .label_at = 4u, .label_len = 7u, .role = UI_A11Y_ROLE_BUTTON,
          .flags = UI_A11Y_FLAG_SELECTED | UI_A11Y_FLAG_SELECTABLE,
          .reserved = pack_comp(UI_WIN_A11Y_COMP_TAB, UI_WIN_A11Y_CHECK_UNSET) },
        { .id = 4uLL, .parent = 1uLL, .x = 10.0f, .y = 50.0f, .w = 220.0f, .h = 34.0f,
          .label_at = 11u, .label_len = 7u, .value_at = 18u, .value_len = 3u,
          .role = UI_A11Y_ROLE_TEXT_FIELD, .reserved = pack_comp(UI_WIN_A11Y_COMP_TEXT_ENTRY, UI_WIN_A11Y_CHECK_UNSET) },
        { .id = 5uLL, .parent = 1uLL, .x = 10.0f, .y = 92.0f, .w = 160.0f, .h = 28.0f,
          .label_at = 21u, .label_len = 13u, .role = UI_A11Y_ROLE_BUTTON,
          .flags = UI_A11Y_FLAG_EXPANDED,
          .reserved = pack_comp(UI_WIN_A11Y_COMP_CHECKBOX, UI_WIN_A11Y_CHECK_MIXED) },
        { .id = 6uLL, .parent = 1uLL, .x = 10.0f, .y = 128.0f, .w = 180.0f, .h = 28.0f,
          .label_at = 34u, .label_len = 4u, .value_at = 38u, .value_len = 8u,
          .role = UI_A11Y_ROLE_BUTTON, .reserved = pack_comp(UI_WIN_A11Y_COMP_RANGE, UI_WIN_A11Y_CHECK_UNSET) },
        { .id = 7uLL, .parent = 1uLL, .x = 10.0f, .y = 164.0f, .w = 140.0f, .h = 28.0f,
          .label_at = 46u, .label_len = 8u, .role = UI_A11Y_ROLE_BUTTON,
          .flags = UI_A11Y_FLAG_SELECTED | UI_A11Y_FLAG_CHECKED,
          .reserved = pack_comp(UI_WIN_A11Y_COMP_RADIO, UI_WIN_A11Y_CHECK_ON) },
        { .id = 8uLL, .parent = 1uLL, .x = 10.0f, .y = 200.0f, .w = 120.0f, .h = 28.0f,
          .label_at = 54u, .label_len = 6u, .role = UI_A11Y_ROLE_BUTTON,
          .flags = UI_A11Y_FLAG_DISABLED, .reserved = 0u },
        { .id = 9uLL, .parent = 1uLL, .x = 10.0f, .y = 236.0f, .w = 220.0f, .h = 24.0f,
          .label_at = 60u, .label_len = 8u, .role = UI_A11Y_ROLE_LABEL,
          .reserved = pack_comp(UI_WIN_A11Y_COMP_ALERT, UI_WIN_A11Y_CHECK_UNSET) },
    };
    if (blood_ui_a11y_update(host, nodes, 9uLL, NULL, 0uLL, (const uint8_t *)pool, strlen(pool), 4uLL, 1uLL) != 1uLL) {
        blood_ui_close(host); return 10;
    }
    LRESULT getobj = SendMessageW(hwnd, WM_GETOBJECT, 0u, (LPARAM)-25L);
    if (getobj == 0) { blood_ui_close(host); fprintf(stderr, "WM_GETOBJECT returned 0\n"); return 11; }

    IRawElementProviderSimple *root_s = (IRawElementProviderSimple *)ui_win_a11y_root_for_host(host);
    IRawElementProviderFragment *root_f = NULL, *grp_f = NULL, *cur_f = NULL;
    if (!root_s || FAILED(root_s->lpVtbl->QueryInterface(root_s, &P_IID_Fragment, (void **)&root_f))) {
        blood_ui_close(host); return 12;
    }
    if (FAILED(root_f->lpVtbl->Navigate(root_f, NavigateDirection_FirstChild, &grp_f)) || !grp_f) {
        blood_ui_close(host); return 13;
    }
    if (FAILED(grp_f->lpVtbl->Navigate(grp_f, NavigateDirection_FirstChild, &cur_f)) || !cur_f) {
        blood_ui_close(host); return 14;
    }

    // Walk children: tablist (2), field (4), chk (5), rng (6), radio (7), dis (8), alert (9)
    IRawElementProviderFragment *kids[8] = { 0 };
    int kcount = 0;
    while (cur_f && kcount < 8) {
        kids[kcount++] = cur_f;
        IRawElementProviderFragment *nxt = NULL;
        (void)cur_f->lpVtbl->Navigate(cur_f, NavigateDirection_NextSibling, &nxt);
        cur_f = nxt;
    }
    if (kcount != 7) { blood_ui_close(host); fprintf(stderr, "kcount=%d\n", kcount); return 15; }

    IRawElementProviderFragment *tab0_f = NULL;
    (void)kids[0]->lpVtbl->Navigate(kids[0], NavigateDirection_FirstChild, &tab0_f);
    IRawElementProviderSimple *s_tl = NULL, *s_t0 = NULL, *s_tf = NULL, *s_chk = NULL, *s_rng = NULL, *s_rad = NULL, *s_al = NULL;
    (void)kids[0]->lpVtbl->QueryInterface(kids[0], &P_IID_Simple, (void **)&s_tl);
    if (tab0_f) (void)tab0_f->lpVtbl->QueryInterface(tab0_f, &P_IID_Simple, (void **)&s_t0);
    (void)kids[1]->lpVtbl->QueryInterface(kids[1], &P_IID_Simple, (void **)&s_tf);
    (void)kids[2]->lpVtbl->QueryInterface(kids[2], &P_IID_Simple, (void **)&s_chk);
    (void)kids[3]->lpVtbl->QueryInterface(kids[3], &P_IID_Simple, (void **)&s_rng);
    (void)kids[4]->lpVtbl->QueryInterface(kids[4], &P_IID_Simple, (void **)&s_rad);
    (void)kids[6]->lpVtbl->QueryInterface(kids[6], &P_IID_Simple, (void **)&s_al);

    bool ct_ok = (get_i4_prop(s_tl, P_UIA_ControlTypePropertyId) == P_UIA_TabControlTypeId)
              && (get_i4_prop(s_t0, P_UIA_ControlTypePropertyId) == P_UIA_TabItemControlTypeId)
              && (get_i4_prop(s_tf, P_UIA_ControlTypePropertyId) == P_UIA_EditControlTypeId)
              && (get_i4_prop(s_chk, P_UIA_ControlTypePropertyId) == P_UIA_CheckBoxControlTypeId)
              && (get_i4_prop(s_chk, P_UIA_ToggleStatePropertyId) == 2)
              && (get_i4_prop(s_rng, P_UIA_ControlTypePropertyId) == P_UIA_SliderControlTypeId)
              && (get_i4_prop(s_rad, P_UIA_ControlTypePropertyId) == P_UIA_RadioButtonControlTypeId)
              && (get_i4_prop(s_al, P_UIA_ControlTypePropertyId) == P_UIA_TextControlTypeId);

    VARIANT val_loc; VariantInit(&val_loc);
    (void)s_al->lpVtbl->GetPropertyValue(s_al, P_UIA_LocalizedControlTypePropertyId, &val_loc);
    ct_ok = ct_ok && (val_loc.vt == VT_BSTR && val_loc.bstrVal && wcscmp(val_loc.bstrVal, L"alert") == 0);
    VariantClear(&val_loc);

    IUnknown *pat = NULL;
    IRangeValueProvider *rvp = NULL;
    ISelectionItemProvider *sip = NULL;
    IToggleProvider *tgp = NULL;
    if (SUCCEEDED(s_rng->lpVtbl->GetPatternProvider(s_rng, P_UIA_RangeValuePatternId, &pat)) && pat) {
        (void)pat->lpVtbl->QueryInterface(pat, &P_IID_RangeValue, (void **)&rvp);
        pat->lpVtbl->Release(pat); pat = NULL;
    }
    if (SUCCEEDED(s_t0->lpVtbl->GetPatternProvider(s_t0, P_UIA_SelectionItemPatternId, &pat)) && pat) {
        (void)pat->lpVtbl->QueryInterface(pat, &P_IID_SelectionItem, (void **)&sip);
        pat->lpVtbl->Release(pat); pat = NULL;
    }
    if (SUCCEEDED(s_chk->lpVtbl->GetPatternProvider(s_chk, P_UIA_TogglePatternId, &pat)) && pat) {
        (void)pat->lpVtbl->QueryInterface(pat, &P_IID_Toggle, (void **)&tgp);
        pat->lpVtbl->Release(pat); pat = NULL;
    }

    IValueProvider *vp = NULL;
    if (SUCCEEDED(s_tf->lpVtbl->GetPatternProvider(s_tf, P_UIA_ValuePatternId, &pat)) && pat) {
        (void)pat->lpVtbl->QueryInterface(pat, &P_IID_Value, (void **)&vp);
        pat->lpVtbl->Release(pat); pat = NULL;
    }

    bool pat_ok = false;
    if (rvp && sip && tgp && vp) {
        BSTR tf_val = NULL;
        double v = 0.0, mn = 0.0, mx = 0.0;
        BOOL is_sel = FALSE;
        enum ToggleState ts = ToggleState_Off;
        pat_ok = SUCCEEDED(vp->lpVtbl->get_Value(vp, &tf_val)) && tf_val != NULL && wcscmp(tf_val, L"Ada") == 0
              && SUCCEEDED(rvp->lpVtbl->get_Value(rvp, &v)) && fabs(v - 4.0) < 0.01
              && SUCCEEDED(rvp->lpVtbl->get_Minimum(rvp, &mn)) && fabs(mn - 0.0) < 0.01
              && SUCCEEDED(rvp->lpVtbl->get_Maximum(rvp, &mx)) && fabs(mx - 10.0) < 0.01
              && SUCCEEDED(sip->lpVtbl->get_IsSelected(sip, &is_sel)) && is_sel == TRUE
              && SUCCEEDED(tgp->lpVtbl->get_ToggleState(tgp, &ts)) && ts == ToggleState_Indeterminate
              && SUCCEEDED(rvp->lpVtbl->SetValue(rvp, 6.0))
              && SUCCEEDED(rvp->lpVtbl->SetValue(rvp, 2.0))
              && SUCCEEDED(sip->lpVtbl->Select(sip))
              && SUCCEEDED(tgp->lpVtbl->Toggle(tgp));
        HostEvent aev[8];
        uint64_t na = blood_ui_poll(host, 0uLL, aev, 8uLL);
        pat_ok = pat_ok && na == 4uLL
              && aev[0].kind == UI_EV_A11Y_ACTION && aev[0].mods == UI_WIN_A11Y_ACT_INCREMENT && unpack_id(aev[0]) == 6uLL
              && aev[1].kind == UI_EV_A11Y_ACTION && aev[1].mods == UI_WIN_A11Y_ACT_DECREMENT && unpack_id(aev[1]) == 6uLL
              && aev[2].kind == UI_EV_A11Y_ACTION && aev[2].mods == UI_A11Y_ACT_PRESS && unpack_id(aev[2]) == 3uLL
              && aev[3].kind == UI_EV_A11Y_ACTION && aev[3].mods == UI_A11Y_ACT_PRESS && unpack_id(aev[3]) == 5uLL;

        // Disable node 6 & remove node 5 -> verify UIA HRESULTs
        nodes[5].flags = UI_A11Y_FLAG_DISABLED;
        uint64_t rem5 = 5uLL;
        (void)blood_ui_a11y_update(host, &nodes[5], 1uLL, &rem5, 1uLL, (const uint8_t *)pool, strlen(pool), 0uLL, 0uLL);
        pat_ok = pat_ok && (rvp->lpVtbl->SetValue(rvp, 8.0) == P_UIA_E_ELEMENTNOTENABLED)
              && (tgp->lpVtbl->Toggle(tgp) == P_UIA_E_ELEMENTNOTAVAILABLE);
        if (tf_val) SysFreeString(tf_val);
    }

    if (vp) vp->lpVtbl->Release(vp);

    if (rvp) rvp->lpVtbl->Release(rvp);
    if (sip) sip->lpVtbl->Release(sip);
    if (tgp) tgp->lpVtbl->Release(tgp);
    if (s_tl) s_tl->lpVtbl->Release(s_tl);
    if (s_t0) s_t0->lpVtbl->Release(s_t0);
    if (s_tf) s_tf->lpVtbl->Release(s_tf);
    if (s_chk) s_chk->lpVtbl->Release(s_chk);
    if (s_rng) s_rng->lpVtbl->Release(s_rng);
    if (s_rad) s_rad->lpVtbl->Release(s_rad);
    if (s_al) s_al->lpVtbl->Release(s_al);
    if (tab0_f) tab0_f->lpVtbl->Release(tab0_f);
    for (int i = 0; i < kcount; i++) kids[i]->lpVtbl->Release(kids[i]);
    grp_f->lpVtbl->Release(grp_f);
    root_f->lpVtbl->Release(root_f);
    root_s->lpVtbl->Release(root_s);
    blood_ui_close(host);

    bool ok = ct_ok && pat_ok;
    printf("WIN_IME_UIA_PROBE cf1=(%ld,%ld) cf2=(%ld,%ld) surrogate=1 ct=%d pat=%d -> %s\n",
           cf1.ptCurrentPos.x, cf1.ptCurrentPos.y, cf2.ptCurrentPos.x, cf2.ptCurrentPos.y,
           ct_ok, pat_ok, ok ? "ok" : "FAILED");
    return ok ? 0 : 20;
}
'@
[System.IO.File]::WriteAllText($ProbeCSrc, $ProbeCBody, $Utf8NoBom)

$SmokeUiaExe = Join-Path $Out "smoke_uia_win.exe"
$SmokeShellExe = Join-Path $Out "smoke_shell_win.exe"
$ProbeExe = Join-Path $Out "win_ime_uia_probe.exe"
$NativeExe = Join-Path $Out "vein_win_ime_uia_native.exe"

$BuildCmd = Join-Path $Out "build_and_test.cmd"
$BuildCmdBody = @"
@echo off
call "$VcVars" >nul 2>&1
set "PATH=C:\Program Files\LLVM\bin;$PinDir\tc\bin;%PATH%"
set "BLOOD_STD_STORE=$StdStore"
set "BLOOD_NO_VERDICT_CACHE=1"
cd /d "$Ws"

echo === Compile smoke_uia_win / smoke_shell_win / win_ime_uia_probe ===
clang.exe -std=c23 -O1 -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -DWIN32_LEAN_AND_MEAN -DNOMINMAX -DUNICODE -D_UNICODE -DCOBJMACROS --target=x86_64-pc-windows-msvc -Ipkg/ui -Ipkg/ui/win -Ipkg/ui/mac pkg/ui/win/smoke_uia_win.c -lole32 -loleaut32 -ldwmapi -luser32 -o "$SmokeUiaExe" || exit /b 1
clang.exe -std=c23 -O1 -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -DWIN32_LEAN_AND_MEAN -DNOMINMAX -DUNICODE -D_UNICODE -DCOBJMACROS --target=x86_64-pc-windows-msvc -Ipkg/ui -Ipkg/ui/win -Ipkg/ui/mac pkg/ui/win/smoke_shell_win.c pkg/ui/win/shell_win.c pkg/ui/win/uia_win.c pkg/ui/win/d3d12_win.c pkg/ui/win/text_win.c -ld3d12 -ldxgi -ldcomp -ldwrite -limm32 -lole32 -loleaut32 -ldwmapi -ldxguid -luuid -luser32 -lgdi32 -o "$SmokeShellExe" || exit /b 1
clang.exe -std=c23 -O1 -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -DWIN32_LEAN_AND_MEAN -DNOMINMAX -DUNICODE -D_UNICODE -DCOBJMACROS --target=x86_64-pc-windows-msvc -Ipkg/ui -Ipkg/ui/win -Ipkg/ui/mac "$ProbeCSrc" pkg/ui/win/shell_win.c pkg/ui/win/uia_win.c pkg/ui/win/d3d12_win.c pkg/ui/win/text_win.c -ld3d12 -ldxgi -ldcomp -ldwrite -limm32 -lole32 -loleaut32 -ldwmapi -ldxguid -luuid -luser32 -lgdi32 -o "$ProbeExe" || exit /b 1

echo === Run smoke_uia_win.exe ===
"$SmokeUiaExe" || exit /b 1

echo === Blood test fixtures/win-ime-uia/ime_uia_tests.blood ===
set "BLOOD_UI_FORCE_WARP="
blood.exe test fixtures/win-ime-uia/ime_uia_tests.blood || exit /b 1

echo === Blood build vein_win_ime_uia_native.main ===
blood.exe build vein_win_ime_uia_native.main -o "$NativeExe" || exit /b 1
"@
[System.IO.File]::WriteAllText($BuildCmd, $BuildCmdBody, $Utf8NoBom)

cmd.exe /c $BuildCmd
if ($LASTEXITCODE -ne 0) { throw "Build or headless tests failed (exit=$LASTEXITCODE)" }

# Session 1 interactive runner (smoke_shell_win + win_ime_uia_probe + vein_win_ime_uia_native + live NVDA)
$S1Log = Join-Path $Out "session1_ime_uia.log"
$NvdaLog = Join-Path $Out "nvda.log"
$ShotProof = Join-Path $Out "win_ime_uia_proof.png"
$ShotNvda = Join-Path $Out "win_nvda_live.png"
$S1Script = Join-Path $Out "session1_run.ps1"
$S1Done = Join-Path $Out "session1_ime_uia.done"
$PyAttach = Join-Path $Out "attach_live_pair.py"

$PyAttachBody = @'
import subprocess, sys
native_exe, probe_exe = sys.argv[1], sys.argv[2]
nat = subprocess.Popen([native_exe], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
pr = subprocess.run([probe_exe, '--attach-live'], capture_output=True, text=True, timeout=25)
if pr.stdout.strip():
    print(pr.stdout.strip(), flush=True)
if pr.stderr.strip():
    print(pr.stderr.strip(), flush=True)
print(f'UIA_OUTPROC_EXIT={pr.returncode}', flush=True)
out, err = nat.communicate(timeout=25)
if out.strip():
    print(out.strip(), flush=True)
if err.strip():
    print(err.strip(), flush=True)
print(f'NVDA_NATIVE_EXIT={nat.returncode}', flush=True)
'@
[System.IO.File]::WriteAllText($PyAttach, $PyAttachBody, $Utf8NoBom)

$S1ScriptBody = @"
`$ErrorActionPreference = 'Continue'
`$log = '$S1Log'
`$doneFile = '$S1Done'
`$nvdaLog = '$NvdaLog'
`$nvdaExe = '$NvdaExe'
`$smokeShell = '$SmokeShellExe'
`$probeExe = '$ProbeExe'
`$nativeExe = '$NativeExe'
`$shotProof = '$ShotProof'
`$shotNvda = '$ShotNvda'
`$utf8 = New-Object System.Text.UTF8Encoding `$false

function Log([string]`$msg) {
    for (`$try = 0; `$try -lt 10; `$try++) {
        try {
            `$fs = [System.IO.File]::Open(`$log, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
            try {
                `$sw = New-Object System.IO.StreamWriter(`$fs, `$utf8)
                try { `$sw.WriteLine(`$msg) } finally { `$sw.Dispose() }
            } finally { `$fs.Dispose() }
            return
        } catch [System.IO.IOException] {
            Start-Sleep -Milliseconds 20
        }
    }
}
if (Test-Path `$log) { Remove-Item -Force `$log -ErrorAction SilentlyContinue }
if (Test-Path `$doneFile) { Remove-Item -Force `$doneFile -ErrorAction SilentlyContinue }
Log '=== SESSION1_IME_UIA_START ==='

try {
    Log '=== SMOKE_SHELL_WIN ==='
    & `$smokeShell 2>&1 | ForEach-Object { Log `$_.ToString() }
    Log "SMOKE_SHELL_EXIT=`$LASTEXITCODE"

    Log '=== WIN_IME_UIA_PROBE ==='
    & `$probeExe 2>&1 | ForEach-Object { Log `$_.ToString() }
    Log "PROBE_EXIT=`$LASTEXITCODE"

    Log '=== VEIN_NATIVE_PROOF ==='
    `$env:VEIN_WIN_NVDA_MODE = 'proof'
    `$env:VEIN_WIN_IME_UIA_SCREENSHOT = `$shotProof
    & `$nativeExe 2>&1 | ForEach-Object { Log `$_.ToString() }
    Log "NATIVE_PROOF_EXIT=`$LASTEXITCODE"

    Log '=== NVDA_LIVE_SESSION1 ==='
    if (Test-Path `$nvdaLog) { Remove-Item -Force `$nvdaLog }
    Start-Process -FilePath `$nvdaExe -ArgumentList @('--minimal', '--log-level=10', "--log-file=`$nvdaLog")
    `$nvdaUp = `$false
    for (`$i = 0; `$i -lt 40; `$i++) {
        Start-Sleep -Milliseconds 300
        if (Test-Path `$nvdaLog) {
            `$nTxt = Get-Content `$nvdaLog -Raw -ErrorAction SilentlyContinue
            if (`$nTxt -and (`$nTxt.Contains('postNvdaStartup') -or `$nTxt.Contains('IUIAutomation'))) {
                `$nvdaUp = `$true
                break
            }
        }
    }
    Start-Sleep -Milliseconds 500
    Log "NVDA_LOG_STARTED=`$nvdaUp"

    & `$probeExe '--check-clients' 2>&1 | ForEach-Object { Log `$_.ToString() }
    Log "NVDA_CLIENTS_EXIT=`$LASTEXITCODE"

    `$env:VEIN_WIN_NVDA_MODE = 'nvda'
    `$env:VEIN_WIN_NVDA_SCREENSHOT = `$shotNvda
    `$pyAttach = '$PyAttach'
    & python `$pyAttach `$nativeExe `$probeExe 2>&1 | ForEach-Object { Log `$_.ToString() }
} finally {
    # Mandatory NVDA & test window cleanup
    try {
        Start-Process -FilePath `$nvdaExe -ArgumentList '-q' -Wait -ErrorAction SilentlyContinue
    } catch {}
    Start-Sleep -Milliseconds 600
    Get-Process -Name 'nvda*' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Get-Process -Name 'vein_win_ime_uia_native' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Log '=== SESSION1_DONE ==='
    [System.IO.File]::WriteAllText(`$doneFile, 'DONE', `$utf8)
}
"@
[System.IO.File]::WriteAllText($S1Script, $S1ScriptBody, $Utf8NoBom)

function Read-SharedUtf8([string]$Path) {
    if (-not (Test-Path $Path)) { return "" }
    $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $sr = New-Object System.IO.StreamReader($fs, $Utf8NoBom)
        try { return $sr.ReadToEnd() } finally { $sr.Dispose() }
    } finally { $fs.Dispose() }
}

$TaskName = "VeinWinImeUia_$PID`_$([int][double]::Parse((Get-Date -UFormat '%s')))"
$CreatedTask = $false
try {
    $Tr = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$S1Script`""
    schtasks /Create /TN $TaskName /TR $Tr /SC ONCE /ST 00:00 /IT /F | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "schtasks /Create failed ($LASTEXITCODE)" }
    $CreatedTask = $true
    schtasks /Run /TN $TaskName | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "schtasks /Run failed ($LASTEXITCODE)" }

    $Deadline = (Get-Date).AddSeconds(90)
    $Done = $false
    while ((Get-Date) -lt $Deadline) {
        if (Test-Path $S1Done) {
            $Done = $true
            break
        }
        Start-Sleep -Milliseconds 300
    }
    if (-not $Done) {
        $Partial = if (Test-Path $S1Log) { Read-SharedUtf8 $S1Log } else { "<no log>" }
        throw "Session 1 task timed out after 90s. Partial log:`n$Partial"
    }
} finally {
    if ($CreatedTask) {
        schtasks /Delete /TN $TaskName /F | Out-Null
    }
    Get-Process -Name "nvda*" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}

$FullLog = Read-SharedUtf8 $S1Log
Write-Host "=== Session 1 Log ==="
Write-Host $FullLog

foreach ($req in @("SMOKE_SHELL_EXIT=0", "PROBE_EXIT=0", "NATIVE_PROOF_EXIT=0", "NVDA_NATIVE_EXIT=0", "UIA_OUTPROC_EXIT=0", "WIN_IME_UIA_NATIVE_OK", "NVDA_LIVE_DONE", "UIA_CLIENTS_LISTENING=1")) {
    if (-not $FullLog.Contains($req)) {
        throw "Session 1 verification missing required marker: $req"
    }
}
if (-not $FullLog.Contains("smoke_shell_win[uia]:") -or -not $FullLog.Contains("smoke_shell_win[win32_dcomp]:")) {
    throw "Missing smoke_shell_win uia/win32_dcomp output"
}
foreach ($shot in @($ShotProof, $ShotNvda)) {
    if (-not (Test-Path $shot)) { throw "Missing screenshot: $shot" }
    $hdr = [System.IO.File]::ReadAllBytes($shot)[0..7]
    if ($hdr[0] -ne 0x89 -or $hdr[1] -ne 0x50 -or $hdr[2] -ne 0x4E -or $hdr[3] -ne 0x47) {
        throw "Invalid PNG header on $shot"
    }
}
if (-not (Test-Path $NvdaLog)) { throw "Missing NVDA log at $NvdaLog" }
Write-Host "=== NVDA Log Tail ==="
Get-Content $NvdaLog -Tail 40
Write-Host "WIN_IME_UIA_GATE_OK"
