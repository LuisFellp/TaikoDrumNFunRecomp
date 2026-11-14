# One-time setup: builds the game code from YOUR game files, on this machine. Nothing of the game is in this package.
#
#   .\setup.ps1 -Game <folder with exefs and romfs from your own game>
#
# The folder must hold exefs\main, exefs\sdk and romfs\ (the same layout the game is played from). Needs Windows 10+ x64,
# Python 3.10 - 3.12 (https://www.python.org, "Add to PATH"), and an internet connection once (pip packages + the zig compiler).
# Takes a while (minutes, all cores). Safe to run again: finished steps are kept, a changed game file regenerates.
param(
    [Parameter(Mandatory)] [string]$Game,
    [int]$Jobs = [Environment]::ProcessorCount
)
$ErrorActionPreference = 'Continue'  # (5.1: a native command's stderr would be fatal under 'Stop'; exit codes are checked explicitly)
$root = $PSScriptRoot
Set-Location $root
$Game = (Resolve-Path $Game).Path
foreach ($f in 'exefs\main', 'exefs\sdk') {
    if (-not (Test-Path (Join-Path $Game $f))) { throw "Not found: $(Join-Path $Game $f). Point -Game at the folder that holds exefs and romfs." }
}
# (.NET directly: Get-FileHash is missing when the shell inherited another PowerShell's module path)
function Sha256($path) {
    $h = [System.Security.Cryptography.SHA256]::Create()
    $st = [System.IO.File]::OpenRead($path)
    try { return ([BitConverter]::ToString($h.ComputeHash($st)) -replace '-', '').ToLower() } finally { $st.Dispose() }
}
$baseId = (Get-Content (Join-Path $root 'gamelib.id') -Raw).Trim()

# ---- 1. Python with the three packages the generator needs
$venv = Join-Path $root 'tools\venv'
$vpy = Join-Path $venv 'Scripts\python.exe'
if (-not (Test-Path $vpy)) {
    $py = $null
    foreach ($c in @(@('py', '-3.12'), @('py', '-3.11'), @('py', '-3.10'), @('python'))) {
        try {
            $v = & $c[0] @($c[1..($c.Count)] | Where-Object { $_ }) -c "import sys; print('%d.%d' % sys.version_info[:2])" 2>$null
            if ($LASTEXITCODE -eq 0 -and [version]$v -ge [version]'3.10' -and [version]$v -le [version]'3.12') { $py = $c; break }
        } catch { }
    }
    if (-not $py -and (Get-Command winget -ErrorAction SilentlyContinue)) {
        "Python not found: installing Python 3.12 (winget)..."
        winget install --id Python.Python.3.12 -e --silent --accept-source-agreements --accept-package-agreements | Out-Null
        $p312 = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe'
        if (Test-Path $p312) { $py = @($p312) }
    }
    if (-not $py) { throw "Python 3.10 - 3.12 not found. Install it from python.org (tick 'Add to PATH'), then run this again." }
    "[1/5] Python environment..."
    & $py[0] @($py[1..($py.Count)] | Where-Object { $_ }) -m venv $venv
    if ($LASTEXITCODE) { throw 'venv failed' }
}
& $vpy -c "import capstone, unicorn, lz4" 2>$null
if ($LASTEXITCODE) {
    & $vpy -m pip install -q -r (Join-Path $root 'tools\requirements.txt')
    if ($LASTEXITCODE) { throw 'pip install failed (internet connection?)' }
}

# ---- 2. the compiler (zig, MIT; pinned and checked)
$zigVer = '0.17.0'
$zigSha = 'b5663f69581dcf391293fbf16c06cb80d81d806545ce618b4d0bab7f0eb8c428'
$zig = Join-Path $root "zig\zig-x86_64-windows-$zigVer\zig.exe"
if (-not (Test-Path $zig)) {
    "[2/5] Downloading the compiler (zig $zigVer)..."
    New-Item -ItemType Directory -Force (Join-Path $root 'zig') | Out-Null
    $zip = Join-Path $env:TEMP "zig-x86_64-windows-$zigVer.zip"
    if (-not (Test-Path $zip)) { Invoke-WebRequest -ErrorAction Stop "https://ziglang.org/download/$zigVer/zig-x86_64-windows-$zigVer.zip" -OutFile $zip }
    if ((Sha256 $zip) -ne $zigSha) { Remove-Item $zip; throw 'zig download: checksum mismatch' }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zdir = Join-Path $root 'zig'
    Remove-Item $zdir -Recurse -Force -ErrorAction SilentlyContinue  # (Expand-Archive fails into an existing folder)
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $zdir)
    if (-not (Test-Path $zig)) { throw 'zig did not unpack as expected' }
}

# ---- 3. the generator: game code (AArch64) -> C
$work = Join-Path $root '.build'
$gen = Join-Path $work 'gen'
New-Item -ItemType Directory -Force $gen | Out-Null
foreach ($m in @(@('sdk', '0x7008000000', @('--hle', '..\runtime\hle\hle_symbols.txt')), @('main', '0x7000000000', @()))) {
    $name = $m[0]
    $out = Join-Path $gen $name
    $stamp = Join-Path $gen "$name.ok"
    $src = Join-Path $Game "exefs\$name"
    $key = "$(Sha256 $src)-$baseId"
    if ((Test-Path $stamp) -and ((Get-Content $stamp -Raw).Trim() -eq $key)) { "[3/5] ${name}: already generated"; continue }
    "[3/5] Generating the C code of $name (a few minutes)..."
    Remove-Item $out -Recurse -Force -ErrorAction SilentlyContinue
    Push-Location (Join-Path $root 'tools')
    try {
        & $vpy gen.py $name $src $m[1] $out @($m[2]) --simd c --game taiko 2>&1 | Tee-Object -FilePath (Join-Path $gen "$name.log") | Select-Object -Last 2
        if ($LASTEXITCODE) { throw "gen.py $name failed, see $gen\$name.log" }
    } finally { Pop-Location }
    Set-Content $stamp $key
}
$build = (Get-Content (Join-Path $gen 'main\main_build_id.txt') -Raw).Trim().Substring(0, 16).ToUpper()
if ($build -ne '138A063437CB14AB') { throw "This game build ($build) is not the one this package was made for (138A063437CB14AB)." }
$fullId = "$baseId-$build"

# ---- 4. compile (all cores)
$obj = Join-Path $work 'obj'
New-Item -ItemType Directory -Force $obj | Out-Null
$env:ZIG_GLOBAL_CACHE_DIR = Join-Path $work 'zig-cache'
$env:ZIG_LOCAL_CACHE_DIR = $env:ZIG_GLOBAL_CACHE_DIR
$flags = @('-O1', '-g0', '-fno-strict-aliasing', '-Wno-return-type', '-Wno-unused-label', '-fvisibility=hidden', '-mllvm', '-disable-licm-promotion',
           '-D_FILE_OFFSET_BITS=64', '-mcpu=x86_64_v3', '-Iruntime')
$units = @()
foreach ($m in 'main', 'sdk') {
    Get-ChildItem (Join-Path $gen $m) -Filter *.c | ForEach-Object {
        $units += [pscustomobject]@{ Src = $_.FullName; Obj = Join-Path $obj "$m`_$($_.BaseName).o"; Extra = @() }
    }
}
$units += [pscustomobject]@{ Src = Join-Path $root 'tools\gamelib_entry.c'; Obj = Join-Path $obj 'gamelib_entry.o'; Extra = @("-DGAMELIB_ID=\`"$fullId\`"") }  # (Start-Process joins the arguments as they are: the quotes are the command line's own)
# (an object newer than its source is kept: a stopped setup resumes. The entry always rebuilds: it holds the id.)
$todo = @($units | Where-Object { -not (Test-Path $_.Obj) -or (Get-Item $_.Obj).LastWriteTime -lt (Get-Item $_.Src).LastWriteTime -or $_.Src -like '*gamelib_entry.c' })
"[4/5] Compiling $($todo.Count) of $($units.Count) files on $Jobs cores..."
$running = @(); $done = 0; $failed = $null
$queue = [System.Collections.Queue]::new($todo)
while ($queue.Count -or $running.Count) {
    while ($queue.Count -and $running.Count -lt $Jobs -and -not $failed) {
        $u = $queue.Dequeue()
        $ccArgs = @('cc') + $flags + $u.Extra + @('-c', "`"$($u.Src)`"", '-o', "`"$($u.Obj).tmp`"")  # (quoted: the folder may have spaces)
        $log = "$($u.Obj).log"
        $p = Start-Process -FilePath $zig -ArgumentList $ccArgs -NoNewWindow -PassThru -RedirectStandardError $log
        $null = $p.Handle  # (5.1: without it ExitCode stays empty after the process ends)
        $running += [pscustomobject]@{ P = $p; U = $u; Log = $log }
    }
    Start-Sleep -Milliseconds 200
    $still = @()
    foreach ($r in $running) {
        if ($r.P.HasExited) {
            if ($r.P.ExitCode -eq 0) { Move-Item -Force "$($r.U.Obj).tmp" $r.U.Obj; Remove-Item $r.Log -ErrorAction SilentlyContinue; $done++ }
            else { $failed = $r }
        } else { $still += $r }
    }
    $running = $still
    if ($failed -and -not $running.Count) { break }
    if ($done % 25 -eq 0 -and $todo.Count) { Write-Progress -Activity 'Compiling the game code' -Status "$done / $($todo.Count)" -PercentComplete (100 * $done / $todo.Count) }
}
if ($failed) { throw "Compile failed: $($failed.U.Src)`n$(Get-Content $failed.Log -Raw)" }

# ---- 5. link next to the exe
"[5/5] Linking lasgame.dll..."
$rsp = Join-Path $work 'link.rsp'
($units | ForEach-Object { '"' + ($_.Obj -replace '\\', '/') + '"' }) | Set-Content $rsp
$tmp = Join-Path $root 'lasgame.dll.tmp'
& $zig cc -shared -o $tmp "@$rsp" (Join-Path $root 'lasrecomp.dll.a')
if ($LASTEXITCODE) { throw 'link failed' }
Move-Item -Force $tmp (Join-Path $root 'lasgame.dll') -ErrorAction Stop
Set-Content (Join-Path $root 'lasgame.dll.id') $fullId
"Done. Play with:  .\jogar.ps1 -Game `"$Game`""
