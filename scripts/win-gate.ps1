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
if ($SoakSeconds -le 0 -or $IdleSeconds -le 0 -or $LiveSeconds -le 0) {
    throw "Phase durations must be positive"
}
if ((Get-Process -Id $PID).SessionId -eq 0) {
    throw "Native Win32 gate requires an interactive desktop session; no scheduled-task fallback"
}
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

# The staged SDK must not sit inside another Git worktree: `git apply` can
# otherwise silently skip paths relative to its ancestor repository.
$WorkRoot = if (-not [string]::IsNullOrWhiteSpace($Work)) { Join-Path $Work "build" } else { Join-Path ([IO.Path]::GetTempPath()) "vein-win-gate20" }
New-Item -ItemType Directory -Force -Path $WorkRoot | Out-Null
$WorkRoot = (Resolve-Path -LiteralPath $WorkRoot).Path
$Ancestor = Get-Item -LiteralPath $WorkRoot
while ($null -ne $Ancestor) {
    if (Test-Path -LiteralPath (Join-Path $Ancestor.FullName ".git")) {
        throw "Native gate workspace must be outside a Git worktree: $($Ancestor.FullName)"
    }
    $Ancestor = $Ancestor.Parent
}
$Stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$Out = Join-Path $WorkRoot ("win-gate-$Stamp-" + [guid]::NewGuid().ToString("N"))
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

foreach ($p in @("flow", "anchors", "planned-grid", "composite", "environment", "wheel-residual", "win-host", "win-present-witness", "win-uia-ime", "win-input-authority")) {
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

# Require an explicit actual desktop session. Do not create a scheduled task
# to cross a session/permission boundary; a disconnected runner can use the
# portable fixture tests but cannot score the native desktop gate.
if ((Get-Process -Id $PID).SessionId -eq 0) {
    throw "Native Win32 gate requires an interactive desktop session; no scheduled-task fallback"
}
$PythonPath = (& python -c 'import sys; print(sys.executable)' | Select-Object -Last 1)
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $PythonPath -PathType Leaf)) {
    throw "Could not resolve the direct Python interpreter"
}
$PythonPath = (Resolve-Path -LiteralPath $PythonPath).Path
$RunnerLog = Join-Path $Out "native-gate.stdout.log"
$RunnerErr = Join-Path $Out "native-gate.stderr.log"
$RunnerArgs = @(
    "-u", ('"{0}"' -f $RunnerPy), "--exe", ('"{0}"' -f $GateExe),
    "--dxgi-probe", ('"{0}"' -f $DxgiProbeExe), "--soak-seconds", "$SoakSeconds",
    "--idle-seconds", "$IdleSeconds", "--live-seconds", "$LiveSeconds",
    "--json-out", ('"{0}"' -f $JsonReport)
)
if ($SkipCycles) { $RunnerArgs += "--skip-cycles" }

# Match the Python phase watchdogs with a finite independent parent bound.
$TimeoutSec = (
    240 + [Math]::Max(240, $IdleSeconds + 60) +
    [Math]::Max(240, $LiveSeconds + 60) + 240 + $SoakSeconds + 180 + 60
)
$TimeoutMs = [long]$TimeoutSec * 1000L
if ($TimeoutMs -le 0 -or $TimeoutMs -gt [int]::MaxValue) { throw "Invalid runner deadline" }
$Runner = $null
$RunnerExit = $null
$ParentRetired = $true
try {
    # Bind to the actual interpreter, not a launcher that can spawn an
    # unconstrained second process. Only this owned Python helper is hidden.
    $Runner = Start-Process -FilePath $PythonPath -ArgumentList $RunnerArgs -WindowStyle Hidden -PassThru -RedirectStandardOutput $RunnerLog -RedirectStandardError $RunnerErr
    $null = $Runner.Handle
    if (-not $Runner.WaitForExit([int]$TimeoutMs)) {
        throw "Native gate runner timed out; owned stderr/stdout retained in $Out"
    }
    $RunnerExit = $Runner.ExitCode
} finally {
    if ($Runner) {
        try {
            if (-not $Runner.HasExited) {
                $Runner.Kill()
                if (-not $Runner.WaitForExit(10000)) {
                    $ParentRetired = $false
                }
            }
        } catch {
            $ParentRetired = $false
            Write-Warning "Could not retire the owned Python interpreter: $_"
        } finally {
            $Runner.Dispose()
        }
    }
    # Stop an exact uniquely staged native child only after its Python owner
    # has exited (no more child admission). Never terminate by image name.
    if (-not $ParentRetired) {
        throw "Owned runner retirement unverified; stage needs manual investigation"
    }
    $ExpectedGate = [System.IO.Path]::GetFullPath($GateExe)
    foreach ($Owned in @(Get-Process -Name "vein_win_gate_native" -ErrorAction SilentlyContinue)) {
        try {
            $null = $Owned.Handle
            if ($Owned.Path -and [string]::Equals($Owned.Path, $ExpectedGate, [StringComparison]::OrdinalIgnoreCase)) {
                $Owned.Kill()
                if (-not $Owned.WaitForExit(5000)) {
                    throw "Owned native child failed to retire"
                }
            }
        } finally {
            $Owned.Dispose()
        }
    }
}

Write-Host "=== Native Gate stdout ==="
if (Test-Path -LiteralPath $RunnerLog) { Get-Content -LiteralPath $RunnerLog }
Write-Host "=== Native Gate stderr ==="
if (Test-Path -LiteralPath $RunnerErr) { Get-Content -LiteralPath $RunnerErr }
Write-Host "GATE_RUNNER_EXIT=$RunnerExit"

if (-not (Test-Path -LiteralPath $JsonReport)) {
    throw "Missing JSON telemetry report at $JsonReport"
}
$Report = Get-Content -LiteralPath $JsonReport -Raw -Encoding UTF8 | ConvertFrom-Json
$SoakLabel = $Report.soak_status
$ElapsedNs = $Report.verdict.soak_elapsed_ns
if ($SoakLabel -eq "COMPLETE_2H_SOAK" -and
    ($ElapsedNs -lt 7200000000000 -or -not $Report.verdict.full_2h_soak_complete)) {
    throw "Inconsistent measured 2-hour soak receipt"
}
if ($RunnerExit -ne 0 -or -not $Report.verdict.strict_scoped_evidence_pass) {
    throw "Windows #20 scoped gate failed (soak_status=$SoakLabel measured_ns=$ElapsedNs; live_ledger=$($Report.verdict.live_receipt_ledger_verified))"
}
Write-Host "WIN_GATE_20_SCOPED_OK soak_status=$SoakLabel measured_ns=$ElapsedNs physical_display=BLOCKED_PHYSICAL_SCANOUT_NOT_ESTABLISHED json=$JsonReport"
