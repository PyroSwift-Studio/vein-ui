# Network-free Windows D3D12 host, pointer/scroll parity, and resource recovery gate (#3, #12 Win, #17 Win)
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
$Out = Join-Path $WorkRoot "win-host-$Stamp"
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

# Portable patches + Windows host patch (isolated from Mac/Linux patches)
foreach ($p in @("flow", "anchors", "planned-grid", "composite", "environment", "wheel-residual", "win-host", "win-present-witness")) {
    Apply-VerifiedPatch -PatchName $p
}
if (Test-Path (Join-Path $Repo "patches\blood-v0.0.22-win-uia-ime.patch")) {
    Apply-VerifiedPatch -PatchName "win-uia-ime"
    Apply-VerifiedPatch -PatchName "win-input-authority"
}

Copy-Item -Recurse -Force (Join-Path $Repo "engine") (Join-Path $Ws "engine")
Copy-Item -Recurse -Force (Join-Path $Repo "host_win") (Join-Path $Ws "host_win")
New-Item -ItemType Directory -Force -Path (Join-Path $Ws "fixtures") | Out-Null
Copy-Item -Recurse -Force (Join-Path $Repo "fixtures\win-host") (Join-Path $Ws "fixtures\win-host")

$NativeDir = Join-Path $Ws "fixtures\win-host-native"
New-Item -ItemType Directory -Force -Path $NativeDir | Out-Null
Copy-Item -Force (Join-Path $Repo "fixtures\win-host\native_main.blood.txt") (Join-Path $NativeDir "native_main.blood")
$Utf8NoBom = New-Object System.Text.UTF8Encoding $false

$NativePkg = @'
Package {
    name: "vein_win_host_native"
    version: "0.1.0"
    entry: "vein_win_host_native.main"
    caps: [.Stdio, .Env]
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
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_win", "fixtures/win-host", "fixtures/win-host-native"] }
'@
[System.IO.File]::WriteAllText((Join-Path $Ws "workspace.blood"), $WorkspaceBlood, $Utf8NoBom)

$SmokeWinExe = Join-Path $Out "smoke_win.exe"
$SmokeShellExe = Join-Path $Out "smoke_shell_win.exe"
$SmokeUiaExe = Join-Path $Out "smoke_uia_win.exe"
$NativeExe = Join-Path $Out "vein_win_host_native.exe"

$BuildCmd = Join-Path $Out "build_and_test.cmd"
$BuildCmdBody = @"
@echo off
call "$VcVars" >nul 2>&1
set "PATH=C:\Program Files\LLVM\bin;$PinDir\tc\bin;%PATH%"
set "BLOOD_STD_STORE=$StdStore"
set "BLOOD_NO_VERDICT_CACHE=1"
cd /d "$Ws"

echo === Compile smoke_win / smoke_shell_win / smoke_uia_win ===
clang.exe -std=c23 -O1 -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -DWIN32_LEAN_AND_MEAN -DNOMINMAX -DUNICODE -D_UNICODE -DCOBJMACROS --target=x86_64-pc-windows-msvc -Ipkg/ui -Ipkg/ui/win -Ipkg/ui/mac -DUI_WIN_TEST pkg/ui/win/smoke_win.c pkg/ui/win/d3d12_win.c pkg/ui/win/text_win.c -ld3d12 -ldxgi -ldwrite -lole32 -ldxguid -luser32 -lgdi32 -o "$SmokeWinExe" || exit /b 1
clang.exe -std=c23 -O1 -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -DWIN32_LEAN_AND_MEAN -DNOMINMAX -DUNICODE -D_UNICODE -DCOBJMACROS --target=x86_64-pc-windows-msvc -Ipkg/ui -Ipkg/ui/win -Ipkg/ui/mac pkg/ui/win/smoke_shell_win.c pkg/ui/win/shell_win.c pkg/ui/win/uia_win.c pkg/ui/win/d3d12_win.c pkg/ui/win/text_win.c -ld3d12 -ldxgi -ldcomp -ldwrite -limm32 -lole32 -loleaut32 -ldwmapi -ldxguid -luuid -luser32 -lgdi32 -o "$SmokeShellExe" || exit /b 1
clang.exe -std=c23 -O1 -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -DWIN32_LEAN_AND_MEAN -DNOMINMAX -DUNICODE -D_UNICODE -DCOBJMACROS --target=x86_64-pc-windows-msvc -Ipkg/ui -Ipkg/ui/win -Ipkg/ui/mac pkg/ui/win/smoke_uia_win.c -lole32 -loleaut32 -ldwmapi -luser32 -o "$SmokeUiaExe" || exit /b 1

echo === Blood test fixtures/win-host/host_tests.blood (HW) ===
set "BLOOD_UI_FORCE_WARP="
blood.exe test fixtures/win-host/host_tests.blood || exit /b 1

echo === Blood test fixtures/win-host/host_tests.blood (WARP) ===
set "BLOOD_UI_FORCE_WARP=1"
blood.exe test fixtures/win-host/host_tests.blood || exit /b 1

echo === Blood build vein_win_host_native.main ===
set "BLOOD_UI_FORCE_WARP="
blood.exe build vein_win_host_native.main -o "$NativeExe" || exit /b 1
"@
[System.IO.File]::WriteAllText($BuildCmd, $BuildCmdBody, $Utf8NoBom)

cmd.exe /c $BuildCmd
if ($LASTEXITCODE -ne 0) { throw "Build or host_tests failed (exit=$LASTEXITCODE)" }

$ProbePy = Join-Path $Ws "fixtures\win-host\win_probe.py"
python $ProbePy --out-dir $Out --smoke-win $SmokeWinExe --smoke-uia $SmokeUiaExe --smoke-shell $SmokeShellExe --native-exe $NativeExe
if ($LASTEXITCODE -ne 0) { throw "win_probe.py failed (exit=$LASTEXITCODE)" }

Write-Host "WIN_HOST_GATE_OK"
