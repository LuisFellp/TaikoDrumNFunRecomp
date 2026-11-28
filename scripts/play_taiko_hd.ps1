# Play with upscaled textures, kept in a cache that fills as you play (the way Waddamburo keeps its cache, with the upscaling after the session).
#
#   .\scripts\play_taiko_hd.ps1 -Setup                                  once: Python packages (own venv) and the model files
#   .\scripts\play_taiko_hd.ps1 -Game <folder with exefs and romfs>     play; textures upscaled earlier are used; when the game closes, the new ones
#                                                                       are upscaled (GPU, a few minutes the first times) for the next session
#
# The cache (default: <cache>\dump and <cache>\up under %LOCALAPPDATA%\TaikoRecomp\textures) holds the player's own game art: keep it on this machine.
# Textures matter above 1080p. They cost VRAM (about 1.7 GB more for the menus and one match).
param(
    [string]$Game,
    [switch]$Setup,
    [switch]$NoUpscale,          # play only: don't upscale the new textures afterwards
    [ValidateSet(0, 60, 120)] [int]$Hz = 0,   # 0: what larecomp.ini says
    [string]$Cache = (Join-Path $env:LOCALAPPDATA 'TaikoRecomp\textures'),
    [string]$Exe
)
$ErrorActionPreference = 'Continue'
$repo = Split-Path $PSScriptRoot -Parent
if (-not $Exe) { $Exe = Join-Path $repo 'build\lasrecomp.exe' }
$venv = Join-Path $Cache 'venv'
$py = Join-Path $venv 'Scripts\python.exe'
$model = Join-Path $Cache 'model'
$dump = Join-Path $Cache 'dump'
$up = Join-Path $Cache 'up'
$files = 'realesr-animevideov3-x3.param', 'realesr-animevideov3-x3.bin', 'Real-ESRGAN.LICENSE.txt'

if ($Setup) {
    New-Item -ItemType Directory -Force $model, $dump, $up | Out-Null
    if (-not (Test-Path $py)) { & python -m venv $venv; if ($LASTEXITCODE) { throw 'python -m venv failed: install Python 3.10 - 3.12 ("Add to PATH")' } }
    & $py -m pip install --quiet ncnn numpy pillow scipy texture2ddecoder etcpak
    if ($LASTEXITCODE) { throw 'pip install failed' }
    # the model (Real-ESRGAN, BSD-3-Clause; the ncnn files as Waddamburo ships them)
    foreach ($f in $files) {
        $dst = Join-Path $model $f
        if (-not (Test-Path $dst)) { Invoke-WebRequest "https://raw.githubusercontent.com/LucaSilva-r/Waddamburo-public/HEAD/src/Waddamburo.App/Upscale/$f" -OutFile $dst }
    }
    "ready: $Cache"
    return
}
if (-not $Game) { throw 'Give -Game <folder with exefs and romfs> (or -Setup the first time).' }
if (-not (Test-Path $py) -or -not (Test-Path (Join-Path $model $files[1]))) { throw 'Run .\scripts\play_taiko_hd.ps1 -Setup first.' }
if (-not (Test-Path $Exe)) { throw "No game executable at $Exe (build it first)." }
New-Item -ItemType Directory -Force $dump, $up | Out-Null

$names = 'LARECOMP_TEX_DUMP', 'LARECOMP_TEX_UPSCALE', 'LARECOMP_TAIKO_HZ'
$saved = @{}
foreach ($n in $names) { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }
try {
    $env:LARECOMP_TEX_DUMP = $dump
    $env:LARECOMP_TEX_UPSCALE = $up
    if ($Hz) { $env:LARECOMP_TAIKO_HZ = "$Hz" }
    $p = Start-Process $Exe -ArgumentList '--play', "`"$((Resolve-Path $Game).Path)`"" -PassThru -NoNewWindow
    $null = $p.Handle
    $p.WaitForExit()
    # (the game starts itself again when its address range is taken: wait for that one too)
    while ($child = Get-Process lasrecomp -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $p.StartTime } | Select-Object -First 1) { $child.WaitForExit() }
} finally {
    foreach ($n in $names) { if ($null -eq $saved[$n]) { Remove-Item "Env:$n" -ErrorAction SilentlyContinue } else { Set-Item "Env:$n" $saved[$n] } }
}
if ($NoUpscale) { return }
$new = @(Get-ChildItem $dump -Filter *.bc7 | Where-Object { -not (Test-Path (Join-Path $up ($_.BaseName + '.up'))) })
if (-not $new.Count) { 'textures: nothing new to upscale'; return }
"textures: upscaling $($new.Count) new one(s) for the next session (Ctrl+C stops; what is done is kept)..."
& $py -I (Join-Path $repo 'tools\upscale_textures.py') $dump $up $model
