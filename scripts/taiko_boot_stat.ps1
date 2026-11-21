# Boot statistics: starts the game hidden and muted N times and counts how many boots reach 1200 presented frames within 35 s (a hung boot
# never presents). Compare a setting against the baseline with the same -Runs and -Hz.
#
#   .\scripts\taiko_boot_stat.ps1 -Runs 30 -Hz 60                         baseline
#   .\scripts\taiko_boot_stat.ps1 -Runs 30 -Hz 60 -PinByCore              LARECOMP_PIN_BY_CORE=1
#   .\scripts\taiko_boot_stat.ps1 -Runs 30 -Hz 60 -Cpu 2                  every thread of the game on host CPU 2
#
# Logs of the runs that did not boot are kept in scripts\out\bootstat_<label>_<n>.log (with the hang report).
param(
    [int]$Runs = 30,
    [ValidateSet(60, 120)] [int]$Hz = 60,
    [switch]$PinByCore,
    [int]$Cpu = -1,
    [string]$Game = 'C:\Users\luis1\taikorecomp\dump-console\taikodnf',
    [int]$Timeout = 35,
    [string[]]$ExtraEnv = @(),   # NAME=value pairs for the game (for example LARECOMP_MEM_LOCK=0 LARECOMP_REGION_CHECK=1)
    [switch]$Crumbs,             # write the run's event trail (LARECOMP_CRUMBS) next to its log; kept only for the runs whose log is kept
    [string]$Tag = ''            # added to the label (and the log names) to tell runs apart
)
$repo = Split-Path $PSScriptRoot -Parent
$out = Join-Path $PSScriptRoot 'out'
New-Item -ItemType Directory -Force $out | Out-Null
$label = "${Hz}hz" + $(if ($PinByCore) { '_pin' } elseif ($Cpu -ge 0) { "_cpu$Cpu" } else { '_base' })
if ($Tag) { $label += "_$Tag" }
$names = @('LARECOMP_HIDDEN', 'LARECOMP_AUDIO_GAIN', 'LARECOMP_NO_LAUNCHER', 'LARECOMP_TAIKO_HZ', 'LARECOMP_PIN_BY_CORE', 'LARECOMP_CRUMBS') + @($ExtraEnv | ForEach-Object { ($_ -split '=', 2)[0] })
$saved = @{}
foreach ($n in $names) { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }
$ok = 0; $bad = @(); $aborted = $false
$before = @(Get-Process lasrecomp -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })   # (games already running before this script: not ours)
try {
    $env:LARECOMP_HIDDEN = '1'; $env:LARECOMP_AUDIO_GAIN = '0'; $env:LARECOMP_NO_LAUNCHER = '1'; $env:LARECOMP_TAIKO_HZ = "$Hz"
    if ($PinByCore) { $env:LARECOMP_PIN_BY_CORE = '1' } else { Remove-Item Env:LARECOMP_PIN_BY_CORE -ErrorAction SilentlyContinue }
    foreach ($e in $ExtraEnv) { $kv = $e -split '=', 2; Set-Item "Env:$($kv[0])" $kv[1] }
    $overlapBoots = 0; $overlapTotal = 0
    for ($i = 1; $i -le $Runs; $i++) {
        $log = Join-Path $out "bootstat_${label}_$i.log"
        if ($Crumbs) { $env:LARECOMP_CRUMBS = "$log.crumbs" }
        $p = Start-Process (Join-Path $repo 'build\lasrecomp.exe') -ArgumentList '--play', "`"$Game`"" -PassThru -NoNewWindow `
            -RedirectStandardError $log -RedirectStandardOutput "$log.out"
        $null = $p.Handle
        if ($Cpu -ge 0) { $p.ProcessorAffinity = [IntPtr](1 -shl $Cpu) }
        $booted = $false
        for ($t = 0; $t -lt $Timeout -and -not $p.HasExited; $t++) {
            Start-Sleep 1
            if ($t -ge 8 -and (Test-Path $log)) {
                $m = Select-String -Path $log -Pattern '\[vk\] t=[\d.]+ frame (\d+) ' | Select-Object -Last 1
                if ($m -and [int]$m.Matches[0].Groups[1].Value -ge 1200) { $booted = $true; break }
            }
        }
        # no game may be left behind (a hung boot holds 2 GB): kill, wait, and force the whole tree if it is still there
        if (-not $p.HasExited) { Stop-Process $p -Force -ErrorAction SilentlyContinue }
        if (-not $p.WaitForExit(8000)) { & taskkill /F /T /PID $p.Id 2>&1 | Out-Null; $null = $p.WaitForExit(8000) }
        if (-not $p.HasExited) { "WARNING: process $($p.Id) did not exit" }
        # the game starts itself again when the guest window's address range is taken (main.c REEXEC): that child is not under $p, so taskkill /T on the
        # parent missed it and it ran on hidden for hours. Kill what appeared since the script started (never what was already running).
        foreach ($g in @(Get-Process lasrecomp -ErrorAction SilentlyContinue | Where-Object { $before -notcontains $_.Id })) {
            & taskkill /F /PID $g.Id 2>&1 | Out-Null
            $null = $g.WaitForExit(8000)
        }
        # no display for the GPU (the screen is locked or off): every run would fail the same way, and that is not a hang. Stop, do not count it.
        if (Select-String -Path $log -Pattern 'vkGetPhysicalDeviceSurfaceCapabilitiesKHR.*failed|vkCreateSwapchainKHR.*failed' -Quiet) {
            Remove-Item $log, "$log.out" -ErrorAction SilentlyContinue
            "ABORT at run ${i}: the GPU has no display surface (screen locked or off). Not counted. $ok booted so far."
            $aborted = $true
            break
        }
        $crash = Select-String -Path $log -Pattern '^\*\*\* exception' -Quiet
        $ov = @(Select-String -Path $log -Pattern '^\[regions\] OVERLAP').Count   # (LARECOMP_REGION_CHECK=1: a region added over another)
        if ($ov) { $overlapBoots++; $overlapTotal += $ov }
        if ($booted -and -not $crash -and -not $ov) { $ok++; Remove-Item $log, "$log.out", "$log.crumbs" -ErrorAction SilentlyContinue }
        elseif ($booted -and -not $crash) { $ok++; Remove-Item "$log.out" -ErrorAction SilentlyContinue }   # (booted, but the log with an overlap is kept)
        else { $bad += $i; Remove-Item "$log.out" -ErrorAction SilentlyContinue }
        "run $i/$Runs : " + $(if ($booted -and -not $crash) { 'booted' } else { 'DID NOT BOOT' + $(if ($crash) { ' (crash)' } else { '' }) }) + $(if ($ov) { "  [$ov region overlaps]" } else { '' })
    }
} finally {
    if ($p -and -not $p.HasExited) { & taskkill /F /T /PID $p.Id 2>&1 | Out-Null }   # (stopped in the middle of a run: the game goes with it)
    foreach ($n in $names) { if ($null -eq $saved[$n]) { Remove-Item "Env:$n" -ErrorAction SilentlyContinue } else { Set-Item "Env:$n" $saved[$n] } }
}
if ($aborted) { "RESULT $label : ABORTED (no display), $ok booted before it; nothing to conclude" ; return }
"RESULT $label : $ok of $Runs booted; did not boot: " + $(if ($bad) { $bad -join ', ' } else { 'none' }) + $(if ($ExtraEnv -match 'REGION_CHECK') { "; boots with a region overlap: $overlapBoots ($overlapTotal overlaps)" } else { '' })
