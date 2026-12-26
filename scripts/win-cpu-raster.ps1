# Source/build fixture only unless -ConfirmOwnedWindow is explicit.
param([string]$Pin=(Join-Path $env:USERPROFILE "vein-pin"),[switch]$ConfirmOwnedWindow)
$ErrorActionPreference="Stop"
$Repo=(Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$Pin=(Resolve-Path $Pin).Path
$Source="0d07ddcf89721ce27cff19f8a346029fc0f28937"
$Tree="7111e3714d6d4dee768ee731dde412490493e1c9"
$Blood=Join-Path $Pin "tc\bin\blood.exe"
$Store=Join-Path $Pin "tc\share\blood\std-store"
$PinSource=Join-Path $Pin "source"
$VcVars="C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
if ((Get-FileHash $Blood).Hash.ToLowerInvariant() -ne "c2126a3dcee206c40d7cc2f692b40ea5d200628b51aa944fc9017a485e36823c"){throw "compiler pin"}
if ((Get-FileHash (Join-Path $Store "sysroot.k2")).Hash.ToLowerInvariant() -ne "c7fcd24820b1153a14baca8e3bcf02f985ccaac5381e4766b3aa3bb67ef456dd"){throw "std pin"}
if ((git -C $PinSource rev-parse "$Source`:pkg/ui").Trim() -ne $Tree){throw "ui pin"}
$Out=Join-Path ([IO.Path]::GetTempPath()) ("vein-cpu-win124-"+[guid]::NewGuid().ToString("N"))
$Ws=Join-Path $Out "ws"; New-Item -ItemType Directory -Path $Ws -Force | Out-Null
Write-Host "Evidence directory: $Out"
$Tar=Join-Path $Out "source.tar"
git -C $PinSource archive --format=tar -o $Tar $Source pkg/ui pkg/abi pkg/verify
if($LASTEXITCODE){throw "archive"}
tar -xf $Tar -C $Ws
if($LASTEXITCODE){throw "extract"}
Remove-Item -LiteralPath $Tar
function Stage-Patch([string]$Name){
    $prefix=Join-Path $Repo "patches\blood-v0.0.22-$Name"
    foreach($line in (Get-Content "$prefix.before.sha256")){
        if(!$line.Trim()){continue};$pair=$line.Trim() -split '\s+',2
        if((Get-FileHash (Join-Path $Ws $pair[1])).Hash.ToLowerInvariant() -ne $pair[0]){throw "before $Name $($pair[1])"}
    }
    git -C $Ws apply --check "$prefix.patch";if($LASTEXITCODE){throw "patch check $Name"}
    git -C $Ws apply "$prefix.patch";if($LASTEXITCODE){throw "patch apply $Name"}
    foreach($line in (Get-Content "$prefix.after.sha256")){
        if(!$line.Trim()){continue};$pair=$line.Trim() -split '\s+',2
        if((Get-FileHash (Join-Path $Ws $pair[1])).Hash.ToLowerInvariant() -ne $pair[0]){throw "after $Name $($pair[1])"}
    }
}
foreach($p in @("flow","anchors","planned-grid","composite","environment")){Stage-Patch $p}
Copy-Item -Recurse -LiteralPath (Join-Path $Repo "engine") -Destination (Join-Path $Ws "engine")
New-Item -ItemType Directory -Path (Join-Path $Ws "fixtures") | Out-Null
Copy-Item -Recurse -LiteralPath (Join-Path $Repo "fixtures\cpu-raster-win") -Destination (Join-Path $Ws "fixtures\cpu-raster-win")
'Workspace { members: ["pkg/ui","pkg/ui/authority","pkg/ui/doc","pkg/ui/handoff","pkg/ui/render_plan","pkg/ui/tokens","pkg/abi","pkg/verify","engine","fixtures/cpu-raster-win"] }' | Set-Content -LiteralPath (Join-Path $Ws "workspace.blood") -Encoding utf8NoBOM
$Exe=Join-Path $Out "cpu-raster.exe";$Cmd=Join-Path $Out "build.cmd"
@"
@echo off
call "$VcVars" >nul 2>&1
set "PATH=C:\Program Files\LLVM\bin;$Pin\tc\bin;%PATH%"
set "BLOOD_STD_STORE=$Store"
set "BLOOD_NO_VERDICT_CACHE=1"
set "BLOOD_OBJ_CACHE=$Out\obj-cache"
set "BLOOD_PKG_CACHE=$Out\pkg-cache"
cd /d "$Ws"
blood.exe --db "$Out\db" build vein_cpu_raster_win.main -o "$Exe"
"@ | Set-Content -LiteralPath $Cmd -Encoding ascii
cmd.exe /c $Cmd 2>&1 | Tee-Object -FilePath (Join-Path $Out "build.txt")
if($LASTEXITCODE){throw "build failed"}
Get-FileHash $Exe,(Join-Path $Ws "fixtures\cpu-raster-win\native.c"),(Join-Path $Ws "fixtures\cpu-raster-win\main.blood") | Format-Table -AutoSize
if($ConfirmOwnedWindow){
    $stdout=Join-Path $Out "stdout.txt";$stderr=Join-Path $Out "native.txt"
    $p=Start-Process -FilePath $Exe -PassThru -WindowStyle Normal -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    if(!$p.WaitForExit(45000)){
        # Exact process object created above only, bounded owned fixture watchdog.
        $p.Kill();$p.WaitForExit();throw "owned fixture timed out"
    }
    Get-Content -LiteralPath $stderr
    if($p.ExitCode -ne 0){throw "fixture exit $($p.ExitCode)"}
    $lines=Get-Content -LiteralPath $stderr
    if(@($lines | Where-Object {$_ -match '^CPU_RASTER_DRAW .*visible=1 bitmap_w=1920 bitmap_h=1360 client_w=[1-9][0-9]* client_h=[1-9][0-9]* dpi=[1-9][0-9]*$'}).Count -ne 13){throw "visible paint count"}
    if(@($lines | Where-Object {$_ -match '^CPU_RASTER_MARK .*valid=1 draws='}).Count -ne 6){throw "resource receipt count"}
    if(!($lines -match '^CPU_RASTER_ORDER base_band=1 overlay=1 indexed_clip=1 refusal_atomic=1$')){throw "ordering witness"}
    if(!($lines -match '^CPU_RASTER_PIXELS transparent=1 chart1=1 chart2=1 ')){throw "pixel witness"}
    if(!($lines -match '^CPU_RASTER_OK refusal_preserved_bitmap_and_authority=1 overflow_refused=1 live_draws=12$')){throw "terminal witness"}
}
