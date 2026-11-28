# One hidden, muted boot of the game with scripted input INSIDE the game (LARECOMP_INPUT, events pushed in the game process: nothing reaches the desktop or another app)
# and one picture of the game's own frame (LARECOMP_WINDOW_SHOT: the Vulkan frame, not the screen). Used to find the menu path (title -> Don Katsu Fight) one step at a time.
#
#   .\scripts\taiko_input_probe.ps1 -Keys "600:A:5,900:A:5" -ShotFrame 1800 -Tag a1
#
# -Keys is LARECOMP_INPUT ("frame:BUTTON:frames,..."; BUTTON = A,B,X,Y,L,R,ZL,ZR,PLUS,MINUS,LEFT,UP,RIGHT,DOWN). The frame numbers count presented frames: at 120 Hz they are twice the 60 Hz ones.
# Output: scripts\out\probe_<Tag>.png (the picture) and scripts\out\probe_<Tag>.log (the game's stderr). The game and anything it started again are stopped at the end;
# only processes that did not exist when this script began are touched.
param(
    [string]$Keys = '',
    [int]$ShotFrame = 1800,
    [ValidateSet(60, 120)] [int]$Hz = 60,
    [string]$Tag = 'probe',
    [string]$Game = 'C:\Users\luis1\taikorecomp\dump-console\taikodnf',
    [int]$Timeout = 90,
    [int]$Every = 0,    # also one picture every $Every frames from $From (a contact series of the whole run: LARECOMP_SCREENSHOT_EVERY / _FROM)
    [int]$From = 1,
    [string[]]$ExtraEnv = @()   # NAME=value pairs for the game (LARECOMP_REGION_CHECK=1, LARECOMP_ALIAS_GB=0 ...)
)
$repo = Split-Path $PSScriptRoot -Parent
$out = Join-Path $repo 'scripts\out'
New-Item -ItemType Directory -Force $out | Out-Null
$log = Join-Path $out "probe_$Tag.log"
$png = Join-Path $out "probe_$Tag.png"
$names = @('LARECOMP_HIDDEN', 'LARECOMP_AUDIO_GAIN', 'LARECOMP_NO_LAUNCHER', 'LARECOMP_TAIKO_HZ', 'LARECOMP_INPUT', 'LARECOMP_WINDOW_SHOT', 'LARECOMP_EXIT_AFTER_SHOT', 'LARECOMP_CRUMBS')
$saved = @{}
foreach ($n in $names) { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }
$before = @(Get-Process lasrecomp -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
Set-Location $repo
# The probe never touches the player's save: it plays on a fresh copy of build\save\save_0 (LARECOMP_SAVE_DIR), thrown away with the next run.
$saveCopy = Join-Path $out 'probe_save'
Remove-Item $saveCopy -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $saveCopy | Out-Null
if (Test-Path (Join-Path $repo 'build\save\save_0')) { Copy-Item (Join-Path $repo 'build\save\save_0') $saveCopy -Recurse }
foreach ($n in 'LARECOMP_SAVE_DIR', 'LARECOMP_SCREENSHOT_EVERY', 'LARECOMP_SCREENSHOT_FROM') { $names += $n; $saved[$n] = [Environment]::GetEnvironmentVariable($n) }
$framesDir = 'build\build\frames'; Remove-Item $framesDir -Recurse -Force -ErrorAction SilentlyContinue
$shotFile = 'build\build\window.png'   # (the game writes "build/window.png" relative to the folder of its exe)
Remove-Item $shotFile -ErrorAction SilentlyContinue
try {
    $env:LARECOMP_HIDDEN = '1'; $env:LARECOMP_AUDIO_GAIN = '0'; $env:LARECOMP_NO_LAUNCHER = '1'; $env:LARECOMP_TAIKO_HZ = "$Hz"
    $env:LARECOMP_SAVE_DIR = $saveCopy
    foreach ($e in $ExtraEnv) { $kv = $e -split '=', 2; if (-not $saved.ContainsKey($kv[0])) { $names += $kv[0]; $saved[$kv[0]] = [Environment]::GetEnvironmentVariable($kv[0]) }; Set-Item "Env:$($kv[0])" $kv[1] }
    if ($Every -gt 0) { $env:LARECOMP_SCREENSHOT_EVERY = "$Every"; $env:LARECOMP_SCREENSHOT_FROM = "$From" } else { Remove-Item Env:LARECOMP_SCREENSHOT_EVERY, Env:LARECOMP_SCREENSHOT_FROM -ErrorAction SilentlyContinue }
    $env:LARECOMP_WINDOW_SHOT = "$ShotFrame"; $env:LARECOMP_EXIT_AFTER_SHOT = '1'; $env:LARECOMP_CRUMBS = Join-Path $out "probe_$Tag.crumbs"
    if ($Keys) { $env:LARECOMP_INPUT = $Keys } else { Remove-Item Env:LARECOMP_INPUT -ErrorAction SilentlyContinue }
    $p = Start-Process (Join-Path $repo 'build\lasrecomp.exe') -ArgumentList '--play', "`"$Game`"" -PassThru -NoNewWindow -RedirectStandardError $log -RedirectStandardOutput "$log.out"
    $null = $p.Handle
    $null = $p.WaitForExit($Timeout * 1000)
} finally {
    if ($p -and -not $p.HasExited) { & taskkill /F /T /PID $p.Id 2>&1 | Out-Null; $null = $p.WaitForExit(8000) }
    foreach ($g in @(Get-Process lasrecomp -ErrorAction SilentlyContinue | Where-Object { $before -notcontains $_.Id })) {
        & taskkill /F /PID $g.Id 2>&1 | Out-Null
        $null = $g.WaitForExit(8000)
    }
    foreach ($n in $names) { if ($null -eq $saved[$n]) { Remove-Item "Env:$n" -ErrorAction SilentlyContinue } else { Set-Item "Env:$n" $saved[$n] } }
    Remove-Item "$log.out" -ErrorAction SilentlyContinue
}
if (Test-Path $shotFile) { Move-Item $shotFile $png -Force; "picture: $png" } else { "NO picture (see $log)" }
if ($Every -gt 0 -and (Test-Path $framesDir)) {
    $dst = Join-Path $out "probe_${Tag}_frames"; Remove-Item $dst -Recurse -Force -ErrorAction SilentlyContinue
    Move-Item $framesDir $dst; "series: $dst ($((Get-ChildItem $dst).Count) pictures)"
}
$ex = Select-String -Path $log -Pattern '^\*\*\* exception|vkGetPhysicalDeviceSurfaceCapabilitiesKHR.*failed' | Select-Object -First 2
if ($ex) { $ex | ForEach-Object { $_.Line } }
