# Network-free Windows Resource & Latency Gate (#20 Win Lane — Win32/DComp/D3D12)
param(
    [string]$Pin = (Join-Path $env:USERPROFILE "vein-pin"),
    [string]$Work = "",
    [int]$SoakSeconds = 15,
    [int]$IdleSeconds = 4,
    [int]$LiveSeconds = 3,
    [switch]$SkipCycles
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

if (-not (Test-Path $BloodExe)) { throw "Missing blood.exe at $BloodExe" }
if (-not (Test-Path $StdStore)) { throw "Missing std-store at $StdStore" }
if (-not (Test-Path $PinSource)) { throw "Missing pin source at $PinSource" }
if (-not (Test-Path $ClangExe)) { throw "Missing clang.exe at $ClangExe" }
if (-not (Test-Path $VcVars)) { throw "Missing vcvars64.bat at $VcVars" }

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
$Out = Join-Path $WorkRoot "win-gate-$Stamp"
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

foreach ($p in @("flow", "anchors", "planned-grid", "composite", "environment", "wheel-residual", "win-host", "win-uia-ime")) {
    Apply-VerifiedPatch -PatchName $p
}

Copy-Item -Recurse -Force (Join-Path $Repo "engine") (Join-Path $Ws "engine")
Copy-Item -Recurse -Force (Join-Path $Repo "host_win") (Join-Path $Ws "host_win")
New-Item -ItemType Directory -Force -Path (Join-Path $Ws "fixtures") | Out-Null
Copy-Item -Recurse -Force (Join-Path $Repo "fixtures\win-ime-uia") (Join-Path $Ws "fixtures\win-ime-uia")

$Utf8NoBom = New-Object System.Text.UTF8Encoding $false
$WorkspaceBlood = @'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_win", "fixtures/win-ime-uia"] }
'@
[System.IO.File]::WriteAllText((Join-Path $Ws "workspace.blood"), $WorkspaceBlood, $Utf8NoBom)

$DxgiProbeSrc = Join-Path $Out "win_dxgi_mem_probe.c"
$DxgiProbeBody = @'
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
#include <dxgi1_4.h>
#include <stdint.h>
#include <stdio.h>

static const GUID P_IID_IDXGIFactory1 =
    { 0x770AAE78u, 0xF26Fu, 0x4DBAu, { 0xA8u, 0x29u, 0x25u, 0x3Cu, 0x83u, 0xD1u, 0xB3u, 0x87u } };
static const GUID P_IID_IDXGIAdapter3 =
    { 0x645967A4u, 0x1392u, 0x4310u, { 0xA7u, 0x98u, 0x80u, 0x53u, 0xCEu, 0x3Eu, 0x93u, 0xFDu } };

int main(void) {
    IDXGIFactory1 *fac = NULL;
    if (FAILED(CreateDXGIFactory1(&P_IID_IDXGIFactory1, (void **)&fac)) || !fac) return 2;

    IDXGIAdapter1 *chosen = NULL;
    DXGI_ADAPTER_DESC1 chosen_desc = { 0 };
    for (UINT i = 0u; ; i++) {
        IDXGIAdapter1 *ad = NULL;
        if (fac->lpVtbl->EnumAdapters1(fac, i, &ad) == DXGI_ERROR_NOT_FOUND) break;
        if (!ad) continue;
        DXGI_ADAPTER_DESC1 desc = { 0 };
        if (SUCCEEDED(ad->lpVtbl->GetDesc1(ad, &desc))) {
            if ((desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) == 0u) {
                chosen = ad;
                chosen_desc = desc;
                break;
            }
        }
        ad->lpVtbl->Release(ad);
    }
    if (!chosen) {
        fac->lpVtbl->Release(fac);
        return 3;
    }

    IDXGIAdapter3 *ad3 = NULL;
    DXGI_QUERY_VIDEO_MEMORY_INFO local_info = { 0 };
    DXGI_QUERY_VIDEO_MEMORY_INFO nonlocal_info = { 0 };
    if (SUCCEEDED(chosen->lpVtbl->QueryInterface(chosen, &P_IID_IDXGIAdapter3, (void **)&ad3)) && ad3) {
        (void)ad3->lpVtbl->QueryVideoMemoryInfo(ad3, 0u, DXGI_MEMORY_SEGMENT_GROUP_LOCAL, &local_info);
        (void)ad3->lpVtbl->QueryVideoMemoryInfo(ad3, 0u, DXGI_MEMORY_SEGMENT_GROUP_NON_LOCAL, &nonlocal_info);
        ad3->lpVtbl->Release(ad3);
    }

    char name_utf8[256] = { 0 };
    int nlen = WideCharToMultiByte(CP_UTF8, 0u, chosen_desc.Description, -1, name_utf8, (int)sizeof(name_utf8) - 1, NULL, NULL);
    if (nlen <= 0) snprintf(name_utf8, sizeof(name_utf8), "unknown");

    printf("DXGI_MEM vendor=0x%04X device=0x%04X is_warp=%u local_budget=%llu local_usage=%llu nonlocal_budget=%llu nonlocal_usage=%llu name=%s\n",
           (unsigned)chosen_desc.VendorId,
           (unsigned)chosen_desc.DeviceId,
           (chosen_desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) ? 1u : 0u,
           (unsigned long long)local_info.Budget,
           (unsigned long long)local_info.CurrentUsage,
           (unsigned long long)nonlocal_info.Budget,
           (unsigned long long)nonlocal_info.CurrentUsage,
           name_utf8);

    chosen->lpVtbl->Release(chosen);
    fac->lpVtbl->Release(fac);
    return 0;
}
'@
[System.IO.File]::WriteAllText($DxgiProbeSrc, $DxgiProbeBody, $Utf8NoBom)

$DxgiProbeExe = Join-Path $Out "win_dxgi_mem_probe.exe"
$GateExe = Join-Path $Out "vein_win_gate_native.exe"
$RunnerPy = Join-Path $Ws "fixtures\win-ime-uia\win_cycle_soak.py"
$JsonReport = Join-Path $Out "win_gate_report.json"

$BuildCmd = Join-Path $Out "build_gate.cmd"
$BuildCmdBody = @"
@echo off
call "$VcVars" >nul 2>&1
set "PATH=C:\Program Files\LLVM\bin;$PinDir\tc\bin;%PATH%"
set "BLOOD_STD_STORE=$StdStore"
set "BLOOD_NO_VERDICT_CACHE=1"
cd /d "$Ws"

echo === Compile win_dxgi_mem_probe.exe ===
clang.exe -std=c23 -O2 -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -DWIN32_LEAN_AND_MEAN -DNOMINMAX -DUNICODE -D_UNICODE -DCOBJMACROS --target=x86_64-pc-windows-msvc "$DxgiProbeSrc" -ldxgi -lole32 -luuid -o "$DxgiProbeExe" || exit /b 1

echo === Headless Blood tests (fixtures/win-ime-uia/gate_tests.blood) ===
set "BLOOD_UI_FORCE_WARP=1"
blood.exe test fixtures/win-ime-uia/gate_tests.blood || exit /b 1
set "BLOOD_UI_FORCE_WARP="

echo === Build vein_win_ime_uia.main -> $GateExe ===
move /y "fixtures\win-ime-uia\gate_tests.blood" "fixtures\win-ime-uia\gate_main.blood" >nul || exit /b 1
blood.exe build vein_win_ime_uia.main -o "$GateExe" || exit /b 1
"@
[System.IO.File]::WriteAllText($BuildCmd, $BuildCmdBody, $Utf8NoBom)

cmd.exe /c $BuildCmd
if ($LASTEXITCODE -ne 0) { throw "Build or headless gate tests failed (exit=$LASTEXITCODE)" }

# Session 1 runner via temporary scheduled task (/IT)
$S1Log = Join-Path $Out "session1_gate.log"
$S1Done = Join-Path $Out "session1_gate.done"
$S1Script = Join-Path $Out "session1_gate.ps1"
$SkipFlag = if ($SkipCycles) { "--skip-cycles" } else { "" }

$S1Body = @"
`$ErrorActionPreference = 'Continue'
`$log = '$S1Log'
`$doneFile = '$S1Done'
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
Log '=== SESSION1_GATE_START ==='
try {
    & python '$RunnerPy' --exe '$GateExe' --dxgi-probe '$DxgiProbeExe' --soak-seconds $SoakSeconds --idle-seconds $IdleSeconds --live-seconds $LiveSeconds --json-out '$JsonReport' $SkipFlag 2>&1 | ForEach-Object { Log `$_.ToString() }
    Log "GATE_RUNNER_EXIT=`$LASTEXITCODE"
} finally {
    Get-Process -Name 'vein_win_gate_native' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Log '=== SESSION1_GATE_DONE ==='
    [System.IO.File]::WriteAllText(`$doneFile, 'DONE', `$utf8)
}
"@
[System.IO.File]::WriteAllText($S1Script, $S1Body, $Utf8NoBom)

function Read-SharedUtf8([string]$Path) {
    if (-not (Test-Path $Path)) { return "" }
    $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $sr = New-Object System.IO.StreamReader($fs, $Utf8NoBom)
        try { return $sr.ReadToEnd() } finally { $sr.Dispose() }
    } finally { $fs.Dispose() }
}

$TimeoutSec = [Math]::Max(240, $SoakSeconds + $IdleSeconds + $LiveSeconds + 240)
$TaskName = "VeinWinGate_$PID`_$([int][double]::Parse((Get-Date -UFormat '%s')))"
$CreatedTask = $false
try {
    $Tr = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$S1Script`""
    schtasks /Create /TN $TaskName /TR $Tr /SC ONCE /ST 00:00 /IT /F | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "schtasks /Create failed ($LASTEXITCODE)" }
    $CreatedTask = $true
    schtasks /Run /TN $TaskName | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "schtasks /Run failed ($LASTEXITCODE)" }

    $Deadline = (Get-Date).AddSeconds($TimeoutSec)
    $Done = $false
    while ((Get-Date) -lt $Deadline) {
        if (Test-Path $S1Done) {
            $Done = $true
            break
        }
        Start-Sleep -Milliseconds 500
    }
    if (-not $Done) {
        $Partial = if (Test-Path $S1Log) { Read-SharedUtf8 $S1Log } else { "<no log>" }
        throw "Session 1 gate timed out after ${TimeoutSec}s. Partial log:`n$Partial"
    }
} finally {
    if ($CreatedTask) {
        schtasks /Delete /TN $TaskName /F | Out-Null
    }
    Get-Process -Name "vein_win_gate_native" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}

$FullLog = Read-SharedUtf8 $S1Log
Write-Host "=== Session 1 Gate Log ==="
Write-Host $FullLog

if (-not $FullLog.Contains("GATE_RUNNER_EXIT=0")) {
    throw "Windows #20 gate failed (GATE_RUNNER_EXIT != 0)"
}
if (-not (Test-Path $JsonReport)) {
    throw "Missing JSON telemetry report at $JsonReport"
}
$SoakLabel = if ($SoakSeconds -ge 7200) { "COMPLETE_2H_SOAK" } else { "PARTIAL_PENDING_2H_SOAK" }
Write-Host "WIN_GATE_20_OK soak_status=$SoakLabel json=$JsonReport"
