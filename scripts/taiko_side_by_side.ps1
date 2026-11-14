# Runs the game at 60 Hz and at 120 Hz at the same time, in two windows side by side, to compare them by eye.
#
#   .\scripts\taiko_side_by_side.ps1 -Game <extracted game folder>
#
# - 60 Hz window: sound on, your normal save / settings.
# - 120 Hz window: muted, its own scratch data folder (scripts\out\sbs_data120), so your save is not written by two copies.
# - Both windows are 960x540 (windowed, whatever your settings say): drag them next to each other. Keyboard and the pad go to
#   whichever copy the OS gives them to, so move around the menus with the mouse-free keys on one window at a time (click it first).
# - Everything the game prints and the clock / Lumen / hitch / pace logs go to scripts\out\sbs_<time>_<rate>hz_*.
# Close both windows when done: the summary is printed. A copy that hangs shows up in its _run.log (the boot-hang dump).
param(
    [Parameter(Mandatory)] [string]$Game,
    [string]$Size = '960x540'
)
$repo = Split-Path $PSScriptRoot -Parent
$exe = Join-Path $repo 'build\lasrecomp.exe'
$out = Join-Path $PSScriptRoot 'out'
New-Item -ItemType Directory -Force $out | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$Game = (Resolve-Path $Game).Path
$saved = @{}
foreach ($n in 'LARECOMP_TAIKO_HZ', 'LARECOMP_TAIKO_CLOCK_LOG', 'LARECOMP_TAIKO_LUMEN_LOG', 'LARECOMP_LOG_HITCH_MS', 'LARECOMP_LOG_PACE',
               'LARECOMP_WINDOW', 'LARECOMP_AUDIO_GAIN', 'LARECOMP_DATA_ROOT', 'LARECOMP_NO_LAUNCHER') { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }

function Start-Copy($hz) {
    $prefix = Join-Path $out "sbs_${stamp}_${hz}hz"
    $env:LARECOMP_NO_LAUNCHER = '1'
    $env:LARECOMP_TAIKO_HZ = "$hz"
    $env:LARECOMP_TAIKO_CLOCK_LOG = $prefix
    $env:LARECOMP_TAIKO_LUMEN_LOG = "${prefix}_lumen.txt"
    $env:LARECOMP_LOG_HITCH_MS = if ($hz -eq 120) { '12' } else { '24' }   # a gap between presented frames of more than 1.4 periods
    $env:LARECOMP_LOG_PACE = '1'
    $env:LARECOMP_WINDOW = $Size
    if ($hz -eq 120) {
        $env:LARECOMP_AUDIO_GAIN = '0'
        $env:LARECOMP_DATA_ROOT = Join-Path $out 'sbs_data120'
    } else {
        Remove-Item Env:LARECOMP_AUDIO_GAIN, Env:LARECOMP_DATA_ROOT -ErrorAction SilentlyContinue
    }
    $p = Start-Process -FilePath $exe -ArgumentList '--play', "`"$Game`"" -WorkingDirectory $repo -PassThru `
        -RedirectStandardOutput "${prefix}_run.log" -RedirectStandardError "${prefix}_err.log"
    $null = $p.Handle
    [pscustomobject]@{ Hz = $hz; P = $p; Prefix = $prefix }
}

$copies = @((Start-Copy 60), (Start-Copy 120))
foreach ($n in @($saved.Keys)) { if ($null -eq $saved[$n]) { Remove-Item "Env:$n" -ErrorAction SilentlyContinue } else { Set-Item "Env:$n" $saved[$n] } }  # (unset = Remove-Item: SetEnvironmentVariable($n, $null) leaves an EMPTY variable for the next child)
"Started: 60 Hz (pid $($copies[0].P.Id)) and 120 Hz (pid $($copies[1].P.Id)). Close both windows when done."
$copies | ForEach-Object { $_.P.WaitForExit() }

foreach ($c in $copies) {
    "`n=== $($c.Hz) Hz: exit code $($c.P.ExitCode) ==="
    $run = "$($c.Prefix)_err.log"  # (the game prints on stderr)
    if (Test-Path $run) {
        $hang = Select-String -Path $run -Pattern '\[hang\]' -List
        if ($hang) { "  HANG report in the log (boot hang): $run" }
        $fps = Select-String -Path $run -Pattern '\[vk\] t=.* fps' | Select-Object -Last 1
        if ($fps) { "  last frame-rate line: " + ($fps.Line -replace '\s*\(.*$', '') }
        $hitch = @(Select-String -Path $run -Pattern '^\[hitch\]')
        "  long frames (gap > 1.4 periods): $($hitch.Count)  (the first few are start-up loading)"
    }
    $lum = "$($c.Prefix)_lumen.txt"
    if (Test-Path $lum) {
        $m = @(Get-Content $lum | Select-Object -Skip 1 | ForEach-Object {
            $q = $_ -split ' '; if ($q.Count -ge 6 -and [int]$q[5] -ge 30) { [math]::Round([double]$q[4], 2) } })
        "  Lumen movies (>= 30 consecutive updates): $($m.Count)"
        $m | Group-Object | Sort-Object { [double]$_.Name } | ForEach-Object { "    speed $($_.Name): $($_.Count) movies" }
    }
    $play = "$($c.Prefix)_play.csv"
    if (Test-Path $play) {
        $rows = @(Import-Csv $play)
        if ($rows.Count -gt 100) { "  song updates logged: $($rows.Count)" }
    }
}
"`nFiles: $out\sbs_${stamp}_*"
