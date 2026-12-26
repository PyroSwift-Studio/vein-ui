# Network-free Windows rendering capability gate (#40 Win, #41 Win WARP parity, #43 Win D3D12 assets)
param(
    [string]$Pin = (Join-Path $env:USERPROFILE "vein-pin"),
    [string]$Work = ""
)

$ErrorActionPreference = "Stop"
$Repo = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$PinDir = (Resolve-Path $Pin).Path

$ExpectedSource = "0d07ddcf89721ce27cff19f8a346029fc0f28937"
$ExpectedUiTree = "7111e3714d6d4dee768ee731dde412490493e1c9"
$ExpectedGifSha = "89ae34c2887b7977d6d251bf28b9238beb64e364ba0539f15029283563660bd5"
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
$Out = Join-Path $WorkRoot "win-rendering-$Stamp"
$Ws = Join-Path $Out "ws"
New-Item -ItemType Directory -Force -Path $Ws | Out-Null
Write-Host "Evidence directory: $Out"

# Stage disposable Blood 0d07ddc archive (UI + asset pkgs) without touching $PinDir\source in place.
$SrcTar = Join-Path $Out "src.tar"
git -C $PinSource archive --format=tar -o $SrcTar $ExpectedSource pkg/ui pkg/abi pkg/verify pkg/image pkg/svg pkg/xml pkg/color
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

# Portable patches + Windows host + Windows UIA/IME patches (isolated from Mac/Linux patches)
foreach ($p in @("flow", "anchors", "planned-grid", "composite", "environment", "wheel-residual", "win-host", "win-present-witness", "win-uia-ime", "win-input-authority")) {
    Apply-VerifiedPatch -PatchName $p
}

# Stage additive GIF accessors patch on pkg/image/gif.blood (hash-verified)
$GifBlood = Join-Path $Ws "pkg\image\gif.blood"
$GifGot = (Get-FileHash -Algorithm SHA256 $GifBlood).Hash.ToLowerInvariant()
if ($GifGot -ne $ExpectedGifSha) { throw "gif.blood SHA mismatch: $GifGot != $ExpectedGifSha" }
$GifAddon = [System.IO.File]::ReadAllText((Join-Path $Repo "patches\blood-v0.0.22-gif-accessors.blood"))
$Utf8NoBom = New-Object System.Text.UTF8Encoding $false
[System.IO.File]::AppendAllText($GifBlood, $GifAddon, $Utf8NoBom)
Write-Host "Staged GIF accessor patch cleanly."

Copy-Item -Recurse -Force (Join-Path $Repo "engine") (Join-Path $Ws "engine")
Copy-Item -Recurse -Force (Join-Path $Repo "assets") (Join-Path $Ws "assets")
Copy-Item -Recurse -Force (Join-Path $Repo "host_win") (Join-Path $Ws "host_win")
New-Item -ItemType Directory -Force -Path (Join-Path $Ws "fixtures") | Out-Null
Copy-Item -Recurse -Force (Join-Path $Repo "fixtures\win-rendering") (Join-Path $Ws "fixtures\win-rendering")

$NativeDir = Join-Path $Ws "fixtures\win-rendering-native"
New-Item -ItemType Directory -Force -Path $NativeDir | Out-Null
Copy-Item -Force (Join-Path $Repo "fixtures\win-rendering\native_main.blood.txt") (Join-Path $NativeDir "native_main.blood")

$NativePkg = @'
Package {
    name: "vein_win_rendering_native"
    version: "0.1.0"
    entry: "vein_win_rendering_native.main"
    caps: [.Stdio, .Env, .Clock, .Scheduler]
    deps: [
        Dep { name: "ui", allow_ffi: true },
        Dep { name: "ui.authority" },
        Dep { name: "ui.render_plan" },
        Dep { name: "ui.tokens" },
        Dep { name: "image" },
        Dep { name: "svg" },
        Dep { name: "xml" },
        Dep { name: "vein_ui_engine" },
        Dep { name: "vein_assets" },
        Dep { name: "vein_host_win", allow_ffi: true },
    ]
}
'@
[System.IO.File]::WriteAllText((Join-Path $NativeDir "package.blood"), $NativePkg, $Utf8NoBom)

$WorkspaceBlood = @'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "pkg/image", "pkg/svg", "pkg/xml", "pkg/color", "engine", "assets", "host_win", "fixtures/win-rendering", "fixtures/win-rendering-native"] }
'@
[System.IO.File]::WriteAllText((Join-Path $Ws "workspace.blood"), $WorkspaceBlood, $Utf8NoBom)

$SpecimenExe = Join-Path $Out "win_text_specimen.exe"
$SpecimenCSrc = Join-Path $Ws "fixtures\win-rendering\win_text_specimen.c"
$NativeExe = Join-Path $Out "vein_win_rendering_native.exe"

$BuildCmd = Join-Path $Out "build_and_test.cmd"
$BuildCmdBody = @"
@echo off
call "$VcVars" >nul 2>&1
set "PATH=C:\Program Files\LLVM\bin;$PinDir\tc\bin;%PATH%"
set "BLOOD_STD_STORE=$StdStore"
set "BLOOD_NO_VERDICT_CACHE=1"
cd /d "$Ws"

echo === Compile win_text_specimen.exe (#40 Win) ===
clang.exe -std=c23 -O1 -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -DWIN32_LEAN_AND_MEAN -DNOMINMAX -DUNICODE -D_UNICODE -DCOBJMACROS --target=x86_64-pc-windows-msvc -Ipkg/ui -Ipkg/ui/win -Ipkg/ui/mac "$SpecimenCSrc" pkg/ui/win/d3d12_win.c pkg/ui/win/text_win.c -ld3d12 -ldxgi -ldwrite -lole32 -ldxguid -luser32 -lgdi32 -o "$SpecimenExe" || exit /b 1

echo === Blood test text_cleartype / warp_parity / d3d12_assets (HW) ===
set "BLOOD_UI_FORCE_WARP="
blood.exe test fixtures/win-rendering/text_cleartype_tests.blood || exit /b 1
blood.exe test fixtures/win-rendering/warp_parity_tests.blood || exit /b 1
blood.exe test fixtures/win-rendering/d3d12_assets_tests.blood || exit /b 1

echo === Blood test text_cleartype / warp_parity (WARP) ===
set "BLOOD_UI_FORCE_WARP=1"
blood.exe test fixtures/win-rendering/text_cleartype_tests.blood || exit /b 1
blood.exe test fixtures/win-rendering/warp_parity_tests.blood || exit /b 1

echo === Blood build vein_win_rendering_native.main ===
set "BLOOD_UI_FORCE_WARP="
blood.exe build vein_win_rendering_native.main -o "$NativeExe" || exit /b 1
"@
[System.IO.File]::WriteAllText($BuildCmd, $BuildCmdBody, $Utf8NoBom)

cmd.exe /c $BuildCmd
if ($LASTEXITCODE -ne 0) { throw "Build or Blood tests failed (exit=$LASTEXITCODE)" }

$VerifyPy = Join-Path $Ws "fixtures\win-rendering\verify_win_rendering.py"
python $VerifyPy --repo $Repo --out-dir $Out --specimen-exe $SpecimenExe --native-exe $NativeExe
if ($LASTEXITCODE -ne 0) { throw "verify_win_rendering.py failed (exit=$LASTEXITCODE)" }

Write-Host "WIN_RENDERING_GATE_OK"
