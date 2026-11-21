# Waits for a working display, then captures the order of the memory-map events of 12 boots. For a night: it tries ONE short probe boot every
# -EveryMinutes (a screen that is locked or off makes the GPU fail at start: the game exits in seconds, which is not a result), and when a probe boots
# it runs the batch once and stops. One game process at a time, always cleaned up.
#
#   .\scripts\taiko_when_display.ps1 -Hours 8
#
# Output: scripts\out\when_display.txt (the probe attempts and the batch summary) and the kept logs / event trails bootstat_60hz_base_vamm_*.
param([double]$Hours = 8, [int]$EveryMinutes = 10, [int]$Runs = 12)
$repo = Split-Path $PSScriptRoot -Parent
$out = Join-Path $PSScriptRoot 'out'
New-Item -ItemType Directory -Force $out | Out-Null
$report = Join-Path $out 'when_display.txt'
function Say($t) { ("{0:HH:mm:ss}  {1}" -f (Get-Date), $t) | Add-Content $report }
Set-Content $report ("{0:HH:mm:ss}  waiting for a display (every $EveryMinutes min, up to $Hours h)" -f (Get-Date))
$deadline = (Get-Date).AddHours($Hours)
while ((Get-Date) -lt $deadline) {
    # a probe: one boot of the stat script, 1 run; ABORT in its output = no display
    $r = & (Join-Path $PSScriptRoot 'taiko_boot_stat.ps1') -Runs 1 -Hz 60 -Timeout 25 -Tag probe 2>&1 | Out-String
    if ($r -match 'ABORT') { Say 'probe: no display surface, waiting'; Start-Sleep -Seconds ($EveryMinutes * 60); continue }
    Say "probe: the game started ($($r.Trim() -replace '\s+', ' '))"
    $b = & (Join-Path $PSScriptRoot 'taiko_boot_stat.ps1') -Runs $Runs -Hz 60 -Timeout 50 -Tag vamm -Crumbs -ExtraEnv 'LARECOMP_REGION_CHECK=1' 2>&1 | Out-String
    Say ("batch: " + ($b.Trim() -split "`n" | Select-Object -Last 3) -join ' | ')
    Say 'done'
    return
}
Say 'gave up: no display during the whole period'
