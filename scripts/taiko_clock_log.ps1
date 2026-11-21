# Taiko build: play the game normally at 60 or 120 Hz with the clock log on, then print how each game clock ran against the wall clock.
#
#   .\scripts\taiko_clock_log.ps1 -Hz 120 -Game <extracted game folder>
#
# A visible window with sound (this is for you to play: a song, a mini-game, the calibration screen). Quit the game when done; the
# summary is printed and the CSVs stay in scripts\out\clock_<Hz>_*.csv:
#   play clock  (a song)        ms of game clock per ms of wall clock must be 1.0000 at both rates
#   mini-game clock             the same; the mini-game's step is NOT ported yet, so at 120 Hz it is expected to read 2.0
#   Lumen movies               speed of every movie; 1.00 = real time (menus and effects included), 2.00 = twice as fast
#   note adjust (calibration)   the ms handed to each player when a song or mini-game starts
param(
    [Parameter(Mandatory)] [string]$Game,
    [ValidateSet(60, 120)] [int]$Hz = 120
)
$repo = Split-Path $PSScriptRoot -Parent
$out = Join-Path $PSScriptRoot 'out'
New-Item -ItemType Directory -Force $out | Out-Null
$prefix = Join-Path $out "clock_$Hz"
Remove-Item "${prefix}_*.csv" -ErrorAction SilentlyContinue
Remove-Item "${prefix}_game*.log" -ErrorAction SilentlyContinue
$env:LARECOMP_TAIKO_HZ = "$Hz"
$env:LARECOMP_TAIKO_CLOCK_LOG = $prefix
$env:LARECOMP_CRUMBS = "${prefix}_crumbs.txt"  # every file opened, button pressed, save mounted, sound started, with its time
$env:LARECOMP_AUDOUT_WAV = "${prefix}_audout.raw"  # what the game hands to the audio device (see audio_peaks.ps1 in this folder)
$env:LARECOMP_TAIKO_LUMEN_LOG = "${prefix}_lumen.txt"
# everything the game prints (a crash message, a hang report) goes to ${prefix}_game.log: the console window closes with the game
Start-Process -FilePath (Join-Path $repo 'build\lasrecomp.exe') -ArgumentList '--play', "`"$Game`"" -WorkingDirectory $repo -Wait `
    -RedirectStandardError "${prefix}_game.log" -RedirectStandardOutput "${prefix}_game_out.log"
Remove-Item Env:LARECOMP_CRUMBS, Env:LARECOMP_AUDOUT_WAV, Env:LARECOMP_TAIKO_LUMEN_LOG, Env:LARECOMP_TAIKO_CLOCK_LOG, Env:LARECOMP_TAIKO_HZ -ErrorAction SilentlyContinue

# the longest run of rows whose clock keeps increasing without a gap of more than 2 s of wall time
function Longest($rows, $clockCol) {
    $best = @(); $cur = @()
    foreach ($r in $rows) {
        if ($cur.Count -and (([double]$r.$clockCol -lt [double]$cur[-1].$clockCol) -or (([double]$r.wall_ns - [double]$cur[-1].wall_ns) -gt 2e9))) {
            if ($cur.Count -gt $best.Count) { $best = $cur }
            $cur = @()
        }
        $cur += $r
    }
    if ($cur.Count -gt $best.Count) { $best = $cur }
    return $best
}
foreach ($f in @(@('play', 'clock_ms'), @('mini', 'clock_ms'))) {
    $path = "${prefix}_$($f[0]).csv"
    if (-not (Test-Path $path)) { continue }
    $rows = @(Import-Csv $path)
    if ($rows.Count -lt 10) { "{0}: {1} rows (not played)" -f $f[0], $rows.Count; continue }
    $seg = @(Longest $rows $f[1])
    $wall = ([double]$seg[-1].wall_ns - [double]$seg[0].wall_ns) / 1e6
    $clk = [double]$seg[-1].($f[1]) - [double]$seg[0].($f[1])
    "{0} clock: {1} updates over {2:N1} s of wall time, {3:N1} updates/s, clock per wall ms = {4:N4}" -f $f[0], $seg.Count, ($wall / 1000), (($seg.Count - 1) / ($wall / 1000)), ($clk / $wall)
}
$adj = "${prefix}_adjust.csv"
if (Test-Path $adj) { "note adjust (ms) handed to the players: " + ((Import-Csv $adj | Group-Object player, adjust_ms | ForEach-Object { "$($_.Name) x$($_.Count)" }) -join '; ') }

# every Lumen movie (menus, the lane, effects) that ran at least 30 consecutive updates: its own clock per wall ms. 1.00 = real time.
$lum = "${prefix}_lumen.txt"
if (Test-Path $lum) {
    $m = @(Get-Content $lum | Select-Object -Skip 1 | ForEach-Object { $p = $_ -split ' '; if ($p.Count -ge 6 -and [int]$p[5] -ge 30) { [pscustomobject]@{ Speed = [math]::Round([double]$p[4], 2); Updates = [int]$p[5] } } })
    "Lumen movies (>= 30 consecutive updates): " + $m.Count
    $m | Group-Object Speed | Sort-Object { [double]$_.Name } | ForEach-Object { "  speed {0}: {1} movies" -f $_.Name, $_.Count }
}
& (Join-Path $PSScriptRoot 'audio_peaks.ps1') "${prefix}_audout.raw"
