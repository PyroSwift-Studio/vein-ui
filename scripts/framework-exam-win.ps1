# Network-free Windows native D3D12 + DirectWrite + IMM32 + COM UIA + NVDA qualification gate for #56.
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
$Out = Join-Path $WorkRoot "framework-exam-win-$Stamp"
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

# Portable patches + win-host + win-uia-ime (isolated from Mac/Linux patches; pkg/image not used by #56 board)
foreach ($p in @("flow", "anchors", "planned-grid", "composite", "environment", "wheel-residual", "win-host", "win-present-witness", "win-uia-ime", "win-input-authority")) {
    Apply-VerifiedPatch -PatchName $p
}

Copy-Item -Recurse -Force (Join-Path $Repo "engine") (Join-Path $Ws "engine")
Copy-Item -Recurse -Force (Join-Path $Repo "host_win") (Join-Path $Ws "host_win")
New-Item -ItemType Directory -Force -Path (Join-Path $Ws "fixtures") | Out-Null
Copy-Item -Recurse -Force (Join-Path $Repo "fixtures\framework-exam") (Join-Path $Ws "fixtures\framework-exam")
Move-Item -Force (Join-Path $Ws "fixtures\framework-exam\dashboard.blood") (Join-Path $Ws "engine\exam_dashboard.blood")
Get-ChildItem -Path $Ws -Recurse -Filter '._*' -Force -ErrorAction SilentlyContinue | Remove-Item -Force

$NativeDir = Join-Path $Ws "fixtures\framework-exam-win"
New-Item -ItemType Directory -Force -Path $NativeDir | Out-Null
Copy-Item -Force (Join-Path $Repo "fixtures\framework-exam\win_main.blood.txt") (Join-Path $NativeDir "win_main.blood")

$Utf8NoBom = New-Object System.Text.UTF8Encoding $false
$WinPkg = @'
Package {
    name: "vein_framework_exam_win"
    version: "0.1.0"
    entry: "vein_framework_exam_win.main"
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
[System.IO.File]::WriteAllText((Join-Path $NativeDir "package.blood"), $WinPkg, $Utf8NoBom)

$WorkspaceBlood = @'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_win", "fixtures/framework-exam", "fixtures/framework-exam-win"] }
'@
[System.IO.File]::WriteAllText((Join-Path $Ws "workspace.blood"), $WorkspaceBlood, $Utf8NoBom)

# Record exact input source SHA-256 hashes before compiling/running
$SourceFiles = @(
    Get-ChildItem (Join-Path $Repo "engine\*.blood")
    Get-ChildItem (Join-Path $Repo "host_win\*.blood")
    Get-ChildItem (Join-Path $Repo "fixtures\framework-exam\*.blood")
    Get-Item (Join-Path $Repo "fixtures\framework-exam\win_main.blood.txt")
    Get-Item (Join-Path $Repo "fixtures\framework-exam\win_probe.py")
    Get-Item (Join-Path $Repo "docs\framework-exam-budgets.md")
    Get-ChildItem (Join-Path $Repo "patches\blood-v0.0.22-flow*")
    Get-ChildItem (Join-Path $Repo "patches\blood-v0.0.22-anchors*")
    Get-ChildItem (Join-Path $Repo "patches\blood-v0.0.22-planned-grid*")
    Get-ChildItem (Join-Path $Repo "patches\blood-v0.0.22-composite*")
    Get-ChildItem (Join-Path $Repo "patches\blood-v0.0.22-environment*")
    Get-ChildItem (Join-Path $Repo "patches\blood-v0.0.22-wheel-residual*")
    Get-ChildItem (Join-Path $Repo "patches\blood-v0.0.22-win-host*")
    Get-ChildItem (Join-Path $Repo "patches\blood-v0.0.22-win-uia-ime*")
    Get-Item (Join-Path $Repo "scripts\framework-exam-win.ps1")
)
$HashLines = foreach ($f in ($SourceFiles | Where-Object { -not $_.Name.StartsWith('._') } | Sort-Object FullName -Unique)) {
    $rel = $f.FullName.Substring($Repo.Length + 1) -replace '\\', '/'
    $h = (Get-FileHash -Algorithm SHA256 $f.FullName).Hash.ToLowerInvariant()
    "$h  $rel"
}
$SourcesText = (($HashLines -join "`n") + "`n")
[System.IO.File]::WriteAllText((Join-Path $Out "sources.sha256"), $SourcesText, $Utf8NoBom)

$UiaClientSrc = Join-Path $Out "win_exam_uia_client.c"
$UiaClientBody = @'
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

#define P_UIA_InvokePatternId                    10000
#define P_UIA_ValuePatternId                     10002
#define P_UIA_RangeValuePatternId                10003
#define P_UIA_SelectionItemPatternId             10010
#define P_UIA_ControlTypePropertyId              30003
#define P_UIA_LocalizedControlTypePropertyId     30004
#define P_UIA_EditControlTypeId                  50004
#define P_UIA_ListControlTypeId                  50008
#define P_UIA_SliderControlTypeId                50015
#define P_UIA_TextControlTypeId                  50020
#define P_UIA_E_ELEMENTNOTENABLED                ((HRESULT)0x80040200L)
#define P_UIA_E_ELEMENTNOTAVAILABLE              ((HRESULT)0x80040201L)

static const GUID P_IID_Fragment =
    { 0xF7063DA8u, 0x8359u, 0x439Cu, { 0x92u, 0x97u, 0xBBu, 0xC5u, 0x29u, 0x9Au, 0x7Du, 0x87u } };
static const GUID P_IID_Simple =
    { 0xD6DD68D1u, 0x86FDu, 0x4332u, { 0x86u, 0x66u, 0x9Au, 0xBEu, 0xDEu, 0xA2u, 0xD2u, 0x4Cu } };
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
    if (argc > 1 && strcmp(argv[1], "--check-clients") == 0) {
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
        for (int w = 0; w < 50; w++) {
            target = FindWindowW(NULL, L"Vein #56 Framework Exam (Win NVDA)");
            if (target) break;
            Sleep(150);
        }
        if (!target) { CoUninitialize(); fprintf(stderr, "FindWindowW failed\n"); return 32; }
        IUIAutomation *uia = NULL;
        HRESULT hr = CoCreateInstance(&P_CLSID_CUIAutomation, NULL, CLSCTX_INPROC_SERVER, &P_IID_IUIAutomation, (void **)&uia);
        if (FAILED(hr) || !uia) { CoUninitialize(); return 33; }
        IUIAutomationElement *root = NULL;
        hr = uia->lpVtbl->ElementFromHandle(uia, (UIA_HWND)target, &root);
        if (FAILED(hr) || !root) { uia->lpVtbl->Release(uia); CoUninitialize(); return 34; }
        IUIAutomationCondition *true_cond = NULL;
        int count = 0;
        bool saw_field = false, saw_range = false, invoked_range = false, saw_alert = false;
        HRESULT find_hr = E_FAIL;
        if (SUCCEEDED(uia->lpVtbl->CreateTrueCondition(uia, &true_cond)) && true_cond) {
            for (int attempt = 0; attempt < 25; attempt++) {
                IUIAutomationElementArray *arr = NULL;
                count = 0;
                find_hr = root->lpVtbl->FindAll(root, TreeScope_Subtree, true_cond, &arr);
                if (SUCCEEDED(find_hr) && arr) {
                    (void)arr->lpVtbl->get_Length(arr, &count);
                    if (count >= 6) {
                        for (int i = 0; i < count; i++) {
                            IUIAutomationElement *el = NULL;
                            if (SUCCEEDED(arr->lpVtbl->GetElement(arr, i, &el)) && el) {
                                BSTR nm = NULL;
                                CONTROLTYPEID ct = 0;
                                (void)el->lpVtbl->get_CurrentName(el, &nm);
                                (void)el->lpVtbl->get_CurrentControlType(el, &ct);
                                if (nm && wcscmp(nm, L"Query") == 0 && ct == P_UIA_EditControlTypeId) {
                                    saw_field = true;
                                }
                                if (nm && wcscmp(nm, L"Set threshold") == 0 && ct == P_UIA_TextControlTypeId) {
                                    saw_alert = true;
                                }
                                if (nm && wcscmp(nm, L"Threshold") == 0 && ct == P_UIA_SliderControlTypeId) {
                                    saw_range = true;
                                    IUnknown *pat = NULL;
                                    if (SUCCEEDED(el->lpVtbl->GetCurrentPattern(el, P_UIA_RangeValuePatternId, &pat)) && pat) {
                                        IUIAutomationRangeValuePattern *rp = NULL;
                                        if (SUCCEEDED(pat->lpVtbl->QueryInterface(pat, &P_IID_IUIAutomationRangeValue, (void **)&rp)) && rp) {
                                            if (SUCCEEDED(rp->lpVtbl->SetValue(rp, 10.0))) invoked_range = true;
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
                        if (saw_field && saw_range && invoked_range && saw_alert) break;
                    } else {
                        arr->lpVtbl->Release(arr);
                    }
                }
                Sleep(150);
            }
            true_cond->lpVtbl->Release(true_cond);
        }
        root->lpVtbl->Release(root);
        uia->lpVtbl->Release(uia);
        CoUninitialize();
        printf("UIA_OUTPROC_EXAM hr=0x%08lx count=%d field=%d alert=%d range=%d/%d\n",
               (unsigned long)find_hr, count, saw_field, saw_alert, saw_range, invoked_range);
        return (count >= 6 && saw_field && saw_alert && saw_range && invoked_range) ? 0 : 35;
    }

    static const uint8_t title[] = "Vein #56 UIA Exam";
    uint64_t host = blood_ui_open(900uLL, 640uLL, title, sizeof(title) - 1u, UI_WINDOW_STANDARD | UI_WINDOW_SCALE_1X);
    if (!host) return 1;
    HWND hwnd = (HWND)ui_win_hwnd_for_host(host);
    if (!hwnd) { blood_ui_close(host); return 2; }

    const char *text =
        "BoardRecords readyQueryqueryThreshold8|0|10|3Set thresholdChoicesFirstUnavailableSecond";
    UiA11yNode nodes[9] = {
        { .id = 1uLL, .parent = 0uLL, .x = 0.0f, .y = 0.0f, .w = 900.0f, .h = 640.0f,
          .label_at = 0u, .label_len = 5u, .role = UI_A11Y_ROLE_GROUP, .reserved = 0u },
        { .id = 2uLL, .parent = 1uLL, .x = 80.0f, .y = 0.0f, .w = 180.0f, .h = 24.0f,
          .label_at = 5u, .label_len = 13u, .role = UI_A11Y_ROLE_LABEL,
          .reserved = pack_comp(UI_WIN_A11Y_COMP_ALERT, UI_WIN_A11Y_CHECK_UNSET) },
        { .id = 3uLL, .parent = 1uLL, .x = 120.0f, .y = 140.0f, .w = 140.0f, .h = 30.0f,
          .label_at = 18u, .label_len = 5u, .value_at = 23u, .value_len = 5u,
          .role = UI_A11Y_ROLE_TEXT_FIELD,
          .reserved = pack_comp(UI_WIN_A11Y_COMP_TEXT_ENTRY, UI_WIN_A11Y_CHECK_UNSET) },
        { .id = 4uLL, .parent = 1uLL, .x = 120.0f, .y = 175.0f, .w = 140.0f, .h = 25.0f,
          .label_at = 28u, .label_len = 9u, .value_at = 37u, .value_len = 8u,
          .role = UI_A11Y_ROLE_BUTTON,
          .reserved = pack_comp(UI_WIN_A11Y_COMP_RANGE, UI_WIN_A11Y_CHECK_UNSET) },
        { .id = 5uLL, .parent = 1uLL, .x = 120.0f, .y = 200.0f, .w = 140.0f, .h = 20.0f,
          .label_at = 45u, .label_len = 13u, .role = UI_A11Y_ROLE_LABEL,
          .reserved = pack_comp(UI_WIN_A11Y_COMP_ALERT, UI_WIN_A11Y_CHECK_UNSET) },
        { .id = 6uLL, .parent = 1uLL, .x = 290.0f, .y = 200.0f, .w = 120.0f, .h = 75.0f,
          .label_at = 58u, .label_len = 7u, .role = UI_A11Y_ROLE_GROUP,
          .reserved = pack_comp(UI_WIN_A11Y_COMP_LIST_BOX, UI_WIN_A11Y_CHECK_UNSET) },
        { .id = 7uLL, .parent = 6uLL, .x = 0.0f, .y = 0.0f, .w = 120.0f, .h = 25.0f,
          .label_at = 65u, .label_len = 5u, .role = UI_A11Y_ROLE_BUTTON,
          .flags = UI_A11Y_FLAG_SELECTABLE,
          .reserved = pack_comp(UI_WIN_A11Y_COMP_OPTION, UI_WIN_A11Y_CHECK_UNSET) },
        { .id = 8uLL, .parent = 6uLL, .x = 0.0f, .y = 25.0f, .w = 120.0f, .h = 25.0f,
          .label_at = 70u, .label_len = 11u, .role = UI_A11Y_ROLE_BUTTON,
          .flags = UI_A11Y_FLAG_DISABLED | UI_A11Y_FLAG_SELECTABLE,
          .reserved = pack_comp(UI_WIN_A11Y_COMP_OPTION, UI_WIN_A11Y_CHECK_UNSET) },
        { .id = 9uLL, .parent = 6uLL, .x = 0.0f, .y = 50.0f, .w = 120.0f, .h = 25.0f,
          .label_at = 81u, .label_len = 6u, .role = UI_A11Y_ROLE_BUTTON,
          .flags = UI_A11Y_FLAG_SELECTED | UI_A11Y_FLAG_SELECTABLE,
          .reserved = pack_comp(UI_WIN_A11Y_COMP_OPTION, UI_WIN_A11Y_CHECK_UNSET) },
    };

    if (blood_ui_a11y_update(host, nodes, 9uLL, NULL, 0uLL, (const uint8_t *)text, strlen(text), 3uLL, 1uLL) != 1uLL) {
        blood_ui_close(host); return 3;
    }
    if (SendMessageW(hwnd, WM_GETOBJECT, 0u, (LPARAM)-25L) == 0) { blood_ui_close(host); return 4; }

    IRawElementProviderSimple *root_s = (IRawElementProviderSimple *)ui_win_a11y_root_for_host(host);
    IRawElementProviderFragment *root_f = NULL, *grp_f = NULL, *cur_f = NULL;
    if (!root_s || FAILED(root_s->lpVtbl->QueryInterface(root_s, &P_IID_Fragment, (void **)&root_f))) {
        blood_ui_close(host); return 5;
    }
    if (FAILED(root_f->lpVtbl->Navigate(root_f, NavigateDirection_FirstChild, &grp_f)) || !grp_f) {
        blood_ui_close(host); return 6;
    }
    if (FAILED(grp_f->lpVtbl->Navigate(grp_f, NavigateDirection_FirstChild, &cur_f)) || !cur_f) {
        blood_ui_close(host); return 7;
    }

    IRawElementProviderFragment *kids[8] = { 0 };
    int kcount = 0;
    while (cur_f && kcount < 8) {
        kids[kcount++] = cur_f;
        IRawElementProviderFragment *nxt = NULL;
        (void)cur_f->lpVtbl->Navigate(cur_f, NavigateDirection_NextSibling, &nxt);
        cur_f = nxt;
    }
    if (kcount != 5) { blood_ui_close(host); return 8; }

    IRawElementProviderSimple *s_status = NULL, *s_field = NULL, *s_range = NULL, *s_hint = NULL, *s_lb = NULL;
    (void)kids[0]->lpVtbl->QueryInterface(kids[0], &P_IID_Simple, (void **)&s_status);
    (void)kids[1]->lpVtbl->QueryInterface(kids[1], &P_IID_Simple, (void **)&s_field);
    (void)kids[2]->lpVtbl->QueryInterface(kids[2], &P_IID_Simple, (void **)&s_range);
    (void)kids[3]->lpVtbl->QueryInterface(kids[3], &P_IID_Simple, (void **)&s_hint);
    (void)kids[4]->lpVtbl->QueryInterface(kids[4], &P_IID_Simple, (void **)&s_lb);

    bool roles_ok = (get_i4_prop(s_status, P_UIA_ControlTypePropertyId) == P_UIA_TextControlTypeId)
                 && (get_i4_prop(s_field, P_UIA_ControlTypePropertyId) == P_UIA_EditControlTypeId)
                 && (get_i4_prop(s_range, P_UIA_ControlTypePropertyId) == P_UIA_SliderControlTypeId)
                 && (get_i4_prop(s_hint, P_UIA_ControlTypePropertyId) == P_UIA_TextControlTypeId)
                 && (get_i4_prop(s_lb, P_UIA_ControlTypePropertyId) == P_UIA_ListControlTypeId);

    VARIANT loc; VariantInit(&loc);
    (void)s_status->lpVtbl->GetPropertyValue(s_status, P_UIA_LocalizedControlTypePropertyId, &loc);
    roles_ok = roles_ok && (loc.vt == VT_BSTR && loc.bstrVal && wcscmp(loc.bstrVal, L"alert") == 0);
    VariantClear(&loc);
    if (!roles_ok) { blood_ui_close(host); return 9; }

    IRawElementProviderFragment *opts[4] = { 0 };
    int ocount = 0;
    IRawElementProviderFragment *oc = NULL;
    (void)kids[4]->lpVtbl->Navigate(kids[4], NavigateDirection_FirstChild, &oc);
    while (oc && ocount < 4) {
        opts[ocount++] = oc;
        IRawElementProviderFragment *nxt = NULL;
        (void)oc->lpVtbl->Navigate(oc, NavigateDirection_NextSibling, &nxt);
        oc = nxt;
    }
    if (ocount != 3) { blood_ui_close(host); return 10; }

    IRawElementProviderSimple *s_opt1 = NULL, *s_opt2 = NULL;
    (void)opts[1]->lpVtbl->QueryInterface(opts[1], &P_IID_Simple, (void **)&s_opt1);
    (void)opts[2]->lpVtbl->QueryInterface(opts[2], &P_IID_Simple, (void **)&s_opt2);

    IUnknown *pat = NULL;
    IValueProvider *vp = NULL;
    IRangeValueProvider *rvp = NULL;
    ISelectionItemProvider *sip_dis = NULL, *sip_sel = NULL;
    if (SUCCEEDED(s_field->lpVtbl->GetPatternProvider(s_field, P_UIA_ValuePatternId, &pat)) && pat) {
        (void)pat->lpVtbl->QueryInterface(pat, &P_IID_Value, (void **)&vp);
        pat->lpVtbl->Release(pat); pat = NULL;
    }
    if (SUCCEEDED(s_range->lpVtbl->GetPatternProvider(s_range, P_UIA_RangeValuePatternId, &pat)) && pat) {
        (void)pat->lpVtbl->QueryInterface(pat, &P_IID_RangeValue, (void **)&rvp);
        pat->lpVtbl->Release(pat); pat = NULL;
    }
    if (SUCCEEDED(s_opt1->lpVtbl->GetPatternProvider(s_opt1, P_UIA_SelectionItemPatternId, &pat)) && pat) {
        (void)pat->lpVtbl->QueryInterface(pat, &P_IID_SelectionItem, (void **)&sip_dis);
        pat->lpVtbl->Release(pat); pat = NULL;
    }
    if (SUCCEEDED(s_opt2->lpVtbl->GetPatternProvider(s_opt2, P_UIA_SelectionItemPatternId, &pat)) && pat) {
        (void)pat->lpVtbl->QueryInterface(pat, &P_IID_SelectionItem, (void **)&sip_sel);
        pat->lpVtbl->Release(pat); pat = NULL;
    }

    bool pat_ok = false;
    if (vp && rvp && sip_dis && sip_sel) {
        BSTR val = NULL;
        double v = 0.0, mn = 0.0, mx = 0.0;
        BOOL is_sel = FALSE;
        HostEvent drain[16];
        while (blood_ui_poll(host, 0uLL, drain, 16uLL) > 0uLL) {}

        pat_ok = SUCCEEDED(vp->lpVtbl->get_Value(vp, &val)) && val && wcscmp(val, L"query") == 0
              && SUCCEEDED(rvp->lpVtbl->get_Value(rvp, &v)) && fabs(v - 8.0) < 0.01
              && SUCCEEDED(rvp->lpVtbl->get_Minimum(rvp, &mn)) && fabs(mn - 0.0) < 0.01
              && SUCCEEDED(rvp->lpVtbl->get_Maximum(rvp, &mx)) && fabs(mx - 10.0) < 0.01
              && SUCCEEDED(sip_sel->lpVtbl->get_IsSelected(sip_sel, &is_sel)) && is_sel == TRUE
              && (sip_dis->lpVtbl->Select(sip_dis) == P_UIA_E_ELEMENTNOTENABLED)
              && SUCCEEDED(rvp->lpVtbl->SetValue(rvp, 10.0))
              && SUCCEEDED(sip_sel->lpVtbl->Select(sip_sel));
        HostEvent ev[16];
        uint64_t n = blood_ui_poll(host, 0uLL, ev, 16uLL);
        int a11y_hits = 0;
        bool saw_inc = false, saw_sel = false;
        for (uint64_t i = 0uLL; i < n; i++) {
            if (ev[i].kind == UI_EV_A11Y_ACTION) {
                a11y_hits++;
                if (ev[i].mods == UI_WIN_A11Y_ACT_INCREMENT && unpack_id(ev[i]) == 4uLL) saw_inc = true;
                if (ev[i].mods == UI_A11Y_ACT_PRESS && unpack_id(ev[i]) == 9uLL) saw_sel = true;
            }
        }
        pat_ok = pat_ok && a11y_hits == 2 && saw_inc && saw_sel;

        // Dynamic removal invalidates retired overlay options.
        uint64_t removed_ids[2] = { 8uLL, 9uLL };
        (void)blood_ui_a11y_update(host, nodes, 7uLL, removed_ids, 2uLL, (const uint8_t *)text, strlen(text), 4uLL, 1uLL);
        pat_ok = pat_ok && (sip_sel->lpVtbl->Select(sip_sel) == P_UIA_E_ELEMENTNOTAVAILABLE);
        if (val) SysFreeString(val);
    }

    if (vp) vp->lpVtbl->Release(vp);
    if (rvp) rvp->lpVtbl->Release(rvp);
    if (sip_dis) sip_dis->lpVtbl->Release(sip_dis);
    if (sip_sel) sip_sel->lpVtbl->Release(sip_sel);
    if (s_opt1) s_opt1->lpVtbl->Release(s_opt1);
    if (s_opt2) s_opt2->lpVtbl->Release(s_opt2);
    for (int i = 0; i < ocount; i++) opts[i]->lpVtbl->Release(opts[i]);
    if (s_status) s_status->lpVtbl->Release(s_status);
    if (s_field) s_field->lpVtbl->Release(s_field);
    if (s_range) s_range->lpVtbl->Release(s_range);
    if (s_hint) s_hint->lpVtbl->Release(s_hint);
    if (s_lb) s_lb->lpVtbl->Release(s_lb);
    for (int i = 0; i < kcount; i++) kids[i]->lpVtbl->Release(kids[i]);
    grp_f->lpVtbl->Release(grp_f);
    root_f->lpVtbl->Release(root_f);
    root_s->lpVtbl->Release(root_s);
    blood_ui_close(host);

    if (!pat_ok) return 11;
    printf("WIN_UIA_EXAM_OK\n");
    return 0;
}
'@
[System.IO.File]::WriteAllText($UiaClientSrc, $UiaClientBody, $Utf8NoBom)

$UiaClientExe = Join-Path $Out "win_exam_uia_client.exe"
$WinExamExe = Join-Path $Out "framework_exam_win.exe"

$BuildCmd = Join-Path $Out "build_and_test.cmd"
$BuildCmdBody = @"
@echo off
call "$VcVars" >nul 2>&1
set "PATH=C:\Program Files\LLVM\bin;$PinDir\tc\bin;%PATH%"
set "BLOOD_STD_STORE=$StdStore"
set "BLOOD_NO_VERDICT_CACHE=1"
cd /d "$Ws"

echo === Compile win_exam_uia_client.exe ===
clang.exe -std=c23 -O1 -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -DWIN32_LEAN_AND_MEAN -DNOMINMAX -DUNICODE -D_UNICODE -DCOBJMACROS --target=x86_64-pc-windows-msvc -Ipkg/ui -Ipkg/ui/win -Ipkg/ui/mac "$UiaClientSrc" pkg/ui/win/shell_win.c pkg/ui/win/uia_win.c pkg/ui/win/d3d12_win.c pkg/ui/win/text_win.c -ld3d12 -ldxgi -ldcomp -ldwrite -limm32 -lole32 -loleaut32 -ldwmapi -ldxguid -luuid -luser32 -lgdi32 -o "$UiaClientExe" || exit /b 1

echo === Blood portable exam tests (fixtures/framework-exam/exam_tests.blood) ===
blood.exe test fixtures/framework-exam/exam_tests.blood || exit /b 1

echo === Blood build vein_framework_exam_win.main ===
blood.exe build vein_framework_exam_win.main -o "$WinExamExe" || exit /b 1
"@
[System.IO.File]::WriteAllText($BuildCmd, $BuildCmdBody, $Utf8NoBom)

cmd.exe /c $BuildCmd
if ($LASTEXITCODE -ne 0) { throw "Build or portable exam_tests failed (exit=$LASTEXITCODE)" }

$ProbePy = Join-Path $Ws "fixtures\framework-exam\win_probe.py"
$JsonOut = Join-Path $Out "win_exam_telemetry.json"
python $ProbePy $WinExamExe --uia-client $UiaClientExe --nvda-exe $NvdaExe --out-dir $Out --json-out $JsonOut
if ($LASTEXITCODE -ne 0) { throw "win_probe.py failed (exit=$LASTEXITCODE)" }

# Verify frozen input hashes did not change during execution
foreach ($line in (Get-Content (Join-Path $Out "sources.sha256"))) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    $parts = $line.Trim() -split '\s+', 2
    $want = $parts[0].ToLowerInvariant()
    $rel = $parts[1] -replace '/', '\'
    $got = (Get-FileHash -Algorithm SHA256 (Join-Path $Repo $rel)).Hash.ToLowerInvariant()
    if ($got -ne $want) { throw "Source hash drifted on ${rel}: $got != $want" }
}

Write-Host "FRAMEWORK_EXAM_WIN_GATE_OK"
