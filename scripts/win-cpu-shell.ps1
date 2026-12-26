# Diagnostic only: portable pinned source + isolated CPU patch. No install or global environment.
param([string]$Pin=(Join-Path $env:USERPROFILE "vein-pin"),[switch]$ConfirmOwnedWindow,[switch]$StageOnly,[switch]$CompileOnly)
$ErrorActionPreference="Stop"
$Repo=(Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$Pin=(Resolve-Path $Pin).Path;$Source="0d07ddcf89721ce27cff19f8a346029fc0f28937"
$Src=Join-Path $Pin "source"
if((git -C $Src rev-parse "$Source`:pkg/ui").Trim() -ne "7111e3714d6d4dee768ee731dde412490493e1c9"){throw "pin mismatch"}
$Out=Join-Path ([IO.Path]::GetTempPath()) ("vein-cpu-shell124-"+[guid]::NewGuid().ToString("N"))
$Ws=Join-Path $Out "ws";New-Item -ItemType Directory -Path $Ws -Force | Out-Null
Write-Host "Evidence directory: $Out"
$Tar=Join-Path $Out "pin.tar";git -C $Src archive --format=tar -o $Tar $Source pkg/ui pkg/abi pkg/verify
if($LASTEXITCODE){throw "archive"};tar -xf $Tar -C $Ws;if($LASTEXITCODE){throw "extract"}
Remove-Item -LiteralPath $Tar
$Patch=Join-Path $Repo "patches\blood-v0.0.22-win-cpu-tracer"
function Check-Hashes([string]$File){
    foreach($line in (Get-Content $File)){if(!$line.Trim()){continue};$a=$line.Trim() -split '\s+',2
        if((Get-FileHash (Join-Path $Ws $a[1])).Hash.ToLowerInvariant() -ne $a[0]){throw "hash mismatch $($a[1])"}}
}
Check-Hashes "$Patch.before.sha256"
git -C $Ws apply --check "$Patch.patch";if($LASTEXITCODE){throw "patch check"}
git -C $Ws apply "$Patch.patch";if($LASTEXITCODE){throw "patch apply"}
Check-Hashes "$Patch.after.sha256"
if($StageOnly){Write-Host "CPU_SHELL_STAGE_OK";return}
$vc="C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
New-Item -ItemType Directory -Path "$Ws\fixtures" | Out-Null
Copy-Item -Recurse -LiteralPath "$Repo\fixtures\win-cpu-shell" -Destination "$Ws\fixtures\win-cpu-shell"
New-Item -ItemType Directory -Path "$Ws\fixtures\cpu-raster-win" | Out-Null
Copy-Item -LiteralPath "$Repo\fixtures\cpu-raster-win\native_text_smoke.c" -Destination "$Ws\fixtures\cpu-raster-win\native_text_smoke.c"
$rt=Join-Path ((& "C:\Program Files\LLVM\bin\clang.exe" --print-resource-dir).Trim()) "lib\windows\clang_rt.builtins-x86_64.lib"; if(!(Test-Path -LiteralPath $rt)){throw "installed compiler-rt builtins unavailable"};
$Exe=Join-Path $Out "cpu-shell.exe";$TextExe=Join-Path $Out "cpu-text.exe";$Cmd=Join-Path $Out "build.cmd"
@"
@echo off
call "$vc" >nul 2>&1
set "PATH=C:\Program Files\LLVM\bin;%PATH%"
cd /d "$Ws"
clang.exe -std=c23 -O1 -Wall -Wextra -Werror -DUI_WIN_CPU_TEST -DWIN32_LEAN_AND_MEAN -DNOMINMAX -DUNICODE -D_UNICODE -DCOBJMACROS --target=x86_64-pc-windows-msvc fixtures/win-cpu-shell/native_smoke.c pkg/ui/win/cpu_win.c pkg/ui/win/d3d12_win.c pkg/ui/win/text_win.c pkg/ui/win/shell_win.c pkg/ui/win/uia_win.c -ld3d12 -ldxgi -ldwrite -ldcomp -ldwmapi -limm32 -lole32 -loleaut32 -ldxguid -luser32 -lgdi32 "$rt" -o "$Exe" || exit /b 1
clang.exe -std=c23 -O1 -Wall -Wextra -Werror -DUI_WIN_CPU_TEST -DWIN32_LEAN_AND_MEAN -DNOMINMAX -DUNICODE -D_UNICODE -DCOBJMACROS --target=x86_64-pc-windows-msvc -Ipkg/ui/win fixtures/cpu-raster-win/native_text_smoke.c pkg/ui/win/d3d12_win.c pkg/ui/win/text_win.c pkg/ui/win/shell_win.c pkg/ui/win/uia_win.c -ld3d12 -ldxgi -ldwrite -ldcomp -ldwmapi -limm32 -lole32 -loleaut32 -ldxguid -luser32 -lgdi32 "$rt" -o "$TextExe"
"@ | Set-Content -LiteralPath $Cmd -Encoding ascii
cmd.exe /c $Cmd 2>&1 | Tee-Object -FilePath (Join-Path $Out "build.txt")
if($LASTEXITCODE){throw "strict compile"}
Get-FileHash $Exe,$TextExe
if($CompileOnly){Write-Host "CPU_SHELL_COMPILE_OK";return}
$t=Start-Process -FilePath $TextExe -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $Out "text.txt") -RedirectStandardError (Join-Path $Out "text.error.txt")
if(!$t.WaitForExit(20000)){$t.Kill();$t.WaitForExit();throw "owned text fixture timeout"}
Get-Content -LiteralPath "$Out\text.txt"
if($t.ExitCode -ne 0 -or !(Get-Content -LiteralPath "$Out\text.txt" | Where-Object {$_ -eq 'WIN_CPU_STRICT_TEXT_OK'})){Get-Content -LiteralPath "$Out\text.error.txt";throw "strict native text fixture"}
$args2=if($ConfirmOwnedWindow){@("--confirm-owned-window")}else{@()}
$params=@{FilePath=$Exe;PassThru=$true;WindowStyle="Hidden";RedirectStandardError=(Join-Path $Out "native.txt");RedirectStandardOutput=(Join-Path $Out "stdout.txt")}
if($ConfirmOwnedWindow){$params.WindowStyle="Normal";$params.ArgumentList=$args2}
$p=Start-Process @params
if(!$p.WaitForExit(20000)){$p.Kill();$p.WaitForExit();throw "owned fixture timeout"}
Get-Content -LiteralPath "$Out\native.txt"
if($p.ExitCode -ne 0){throw "fixture exit $($p.ExitCode)"}
if(!(Get-Content -LiteralPath "$Out\native.txt" | Where-Object {$_ -match '^CPU_SHELL_OK partial_glyph_refused=1 atomic=1 fence=0 visible='})){throw "missing exact receipt"}
