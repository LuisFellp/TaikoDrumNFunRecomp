# A/B runs for the crash at the end of a mini-game's results screen. Same flow every time (play the SAME mini-game to its end and
# leave the results screen). Each case sets what it needs for the one run and restores everything afterwards (try/finally).
#
#   .\scripts\taiko_crash_ab.ps1 -Case 1 -Game <folder>   60 Hz
#   .\scripts\taiko_crash_ab.ps1 -Case 2 -Game <folder>   120 Hz, mini-game clock NOT patched (LARECOMP_TAIKO_MINI_SCALE=1): it runs 2x
#   .\scripts\taiko_crash_ab.ps1 -Case 3 -Game <folder>   120 Hz, patched, every thread of the game on ONE host core (CPU 2)
#   .\scripts\taiko_crash_ab.ps1 -Case 4 -Game <folder>   120 Hz, patched, as normal (the case that crashed)
#   .\scripts\taiko_crash_ab.ps1 -Case 5 -Game <folder>   120 Hz, patched, each thread on the host CPU of the core the game gave it (LARECOMP_PIN_BY_CORE=1)
#
# Output: scripts\out\ab<case>_game.log (everything the game prints), ab<case>_mini.csv / _play.csv (clocks). The summary says if the
# game crashed (and where) or exited normally.
param(
    [Parameter(Mandatory)] [ValidateSet(1, 2, 3, 4, 5)] [int]$Case,
    [Parameter(Mandatory)] [string]$Game,
    [int]$Cpu = 2
)
$repo = Split-Path $PSScriptRoot -Parent
$out = Join-Path $PSScriptRoot 'out'
New-Item -ItemType Directory -Force $out | Out-Null
$prefix = Join-Path $out "ab$Case"
Remove-Item "${prefix}_*" -ErrorAction SilentlyContinue
$Game = (Resolve-Path $Game).Path
$hz = if ($Case -eq 1) { 60 } else { 120 }

$names = 'LARECOMP_TAIKO_HZ', 'LARECOMP_TAIKO_CLOCK_LOG', 'LARECOMP_TAIKO_MINI_SCALE', 'LARECOMP_NO_LAUNCHER', 'LARECOMP_AUDIO_GAIN', 'LARECOMP_DATA_ROOT', 'LARECOMP_AUDOUT_WAV', 'LARECOMP_PIN_BY_CORE', 'LARECOMP_CRUMBS'
$saved = @{}
foreach ($n in $names) { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }
try {
    # a clean slate for the run: nothing left over from other tests in this terminal
    foreach ($n in 'LARECOMP_TAIKO_MINI_SCALE', 'LARECOMP_AUDIO_GAIN', 'LARECOMP_DATA_ROOT', 'LARECOMP_PIN_BY_CORE') { Remove-Item "Env:$n" -ErrorAction SilentlyContinue }  # (not SetEnvironmentVariable($n, $null): the child would get an EMPTY variable)
    $env:LARECOMP_NO_LAUNCHER = '1'
    $env:LARECOMP_TAIKO_HZ = "$hz"
    $env:LARECOMP_TAIKO_CLOCK_LOG = $prefix
    $env:LARECOMP_CRUMBS = "${prefix}_crumbs.txt"  # every file opened, button pressed, save mounted, sound started, with its time
    $env:LARECOMP_AUDOUT_WAV = "${prefix}_audout.raw"  # what the game hands to the audio device (see audio_peaks.ps1 in this folder)
    if ($Case -eq 2) { $env:LARECOMP_TAIKO_MINI_SCALE = '1' }
    if ($Case -eq 5) { $env:LARECOMP_PIN_BY_CORE = '1' }
    "Case ${Case}: $hz Hz" + $(switch ($Case) { 2 { ', mini-game clock unpatched' } 3 { ", all threads on CPU $Cpu" } 5 { ', each thread on the CPU of its guest core' } default { '' } })
    $p = Start-Process -FilePath (Join-Path $repo 'build\lasrecomp.exe') -ArgumentList '--play', "`"$Game`"" -WorkingDirectory $repo -PassThru `
        -RedirectStandardError "${prefix}_game.log" -RedirectStandardOutput "${prefix}_game_out.log"
    $null = $p.Handle
    if ($Case -eq 3) { $p.ProcessorAffinity = [IntPtr](1 -shl $Cpu) }  # (threads made later inherit it)
    "Playing: the same mini-game to the end, then out of the results screen. Close the game when back in the menu."
    $p.WaitForExit()
    "exit code $($p.ExitCode)"
} finally {
    foreach ($n in $names) { if ($null -eq $saved[$n]) { Remove-Item "Env:$n" -ErrorAction SilentlyContinue } else { Set-Item "Env:$n" $saved[$n] } }
}

$log = "${prefix}_game.log"
$crash = Select-String -Path $log -Pattern '^\*\*\* exception|^\[crash\]' | Select-Object -First 2
if ($crash) {
    "CRASHED:"; $crash | ForEach-Object { "  " + $_.Line }
    Select-String -Path $log -Pattern 'host pc ' | Select-Object -First 1 | ForEach-Object { "  " + $_.Line.Trim() }
} elseif (Select-String -Path $log -Pattern '^\[hang\] =====' -Quiet) {
    "HANG report in the log"
} else { "no crash, no hang report" }
$mini = "${prefix}_mini.csv"
if (Test-Path $mini) {
    $rows = @(Import-Csv $mini)
    "mini-game clock rows: $($rows.Count)"
    if ($rows.Count -gt 100) {
        $dw = 0.0; $dc = 0.0
        for ($i = 1; $i -lt $rows.Count; $i++) {
            $w = ([double]$rows[$i].wall_ns - [double]$rows[$i - 1].wall_ns) / 1e6; $c = [double]$rows[$i].clock_ms - [double]$rows[$i - 1].clock_ms
            if ($w -gt 0 -and $w -le 100 -and $c -ge 0) { $dw += $w; $dc += $c }
        }
        "mini-game clock per wall ms (intervals under 100 ms): {0:N4}" -f ($dc / $dw)
    }
}
"Files: ${prefix}_*"
& (Join-Path $PSScriptRoot 'audio_peaks.ps1') "${prefix}_audout.raw"
