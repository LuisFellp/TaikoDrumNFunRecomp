# Taiko build: how the frames really reach the display, measured with PresentMon (Intel, MIT; github.com/GameTechDev/PresentMon).
#
# Run it from an ELEVATED PowerShell: unelevated, PresentMon loses the process in most captures. It starts the game (a visible
# window - set  fullscreen = 1  in larecomp.ini first for the full-screen case; sound is muted), waits for the title screen,
# records the presents for -Seconds and prints
#   PresentMode   "Hardware: Independent Flip" / "Hardware: Legacy Flip" = the window goes straight to the display;
#                 "Composed: Flip" = the compositor (DWM) is in the path (VRR does not act, one more frame of latency)
#   FrameTime     ms between presents (the game's rate: 8.33 at 120 Hz, 16.67 at 60)
#   DisplayedTime ms each frame stays on screen (uniform ~8.33 at 120 Hz on a VRR display; uneven on a fixed 165 Hz one)
#   DisplayLatency ms from the present call to the pixels
# CSV: scripts\out\presentmon_<Hz>.csv.
#
#   .\scripts\presentmon_capture.ps1 -Hz 120 -Game <extracted game folder> [-PresentMon <PresentMon-2.6.0-x64.exe>] [-Seconds 40]
param(
    [Parameter(Mandatory)] [string]$Game,
    [ValidateSet(60, 120)] [int]$Hz = 120,
    [string]$PresentMon = 'PresentMon-2.6.0-x64.exe',
    [int]$Seconds = 40,
    [int]$BootSeconds = 50
)
$repo = Split-Path $PSScriptRoot -Parent
$out = Join-Path $PSScriptRoot 'out'
New-Item -ItemType Directory -Force $out | Out-Null
$csv = Join-Path $out "presentmon_$Hz.csv"
Remove-Item $csv -ErrorAction SilentlyContinue
foreach ($v in 'LARECOMP_HIDDEN', 'LARECOMP_NO_AUDIO', 'LARECOMP_INPUT') { Remove-Item "Env:$v" -ErrorAction SilentlyContinue }
$env:LARECOMP_NO_LAUNCHER = '1'
$env:LARECOMP_AUDIO_GAIN = '0'
$env:LARECOMP_NO_USER_INPUT = '1'
$env:LARECOMP_TAIKO_HZ = "$Hz"
# PresentMon starts first and follows the process by name: it has to see the process being created, or it often never
# attaches (seen unelevated; started after the game it lost it in 3 of 4 captures).
$pm = Start-Process -FilePath $PresentMon -PassThru -WindowStyle Hidden -ArgumentList @('--process_name', 'lasrecomp.exe', '--output_file', $csv,
    '--no_console_stats', '--timed', ($BootSeconds + $Seconds), '--terminate_after_timed', '--v2_metrics')
Start-Sleep -Seconds 2
$p = Start-Process -FilePath (Join-Path $repo 'build\lasrecomp.exe') -ArgumentList '--play', $Game -WorkingDirectory $repo -PassThru `
    -RedirectStandardOutput (Join-Path $out "game_$Hz.out") -RedirectStandardError (Join-Path $out "game_$Hz.log")
$pm.WaitForExit(($BootSeconds + $Seconds + 30) * 1000) | Out-Null
if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force }
if (-not (Test-Path $csv)) { "No capture: PresentMon did not see the process (run elevated)."; return }
# (the boot is dropped: only presents after -BootSeconds of PresentMon's clock count)
$rows = @(Import-Csv $csv | Where-Object { [double]::Parse($_.CPUStartTime, [Globalization.CultureInfo]::InvariantCulture) -gt $BootSeconds })
function Stat($name) {
    $v = @($rows | ForEach-Object { $x = 0.0; if ([double]::TryParse($_.$name, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$x)) { $x } } | Sort-Object)
    if ($v.Count -eq 0) { return "{0,-15} no data" -f $name }
    $mean = ($v | Measure-Object -Average).Average
    $sd = [math]::Sqrt((($v | ForEach-Object { ($_ - $mean) * ($_ - $mean) }) | Measure-Object -Average).Average)
    "{0,-15} n={1} mean {2:N3} median {3:N3} p1 {4:N3} p99 {5:N3} sd {6:N3} ms" -f $name, $v.Count, $mean, $v[[int]($v.Count / 2)], $v[[int]($v.Count * 0.01)], $v[[int]($v.Count * 0.99)], $sd
}
"{0} Hz: {1} presents; PresentMode: {2}" -f $Hz, $rows.Count, (($rows | Group-Object PresentMode | ForEach-Object { "$($_.Name) x$($_.Count)" }) -join ', ')
Stat 'FrameTime'
Stat 'DisplayedTime'
Stat 'DisplayLatency'
