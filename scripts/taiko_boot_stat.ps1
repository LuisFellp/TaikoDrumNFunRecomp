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
    [int]$Timeout = 35
)
$repo = Split-Path $PSScriptRoot -Parent
$out = Join-Path $PSScriptRoot 'out'
New-Item -ItemType Directory -Force $out | Out-Null
$label = "${Hz}hz" + $(if ($PinByCore) { '_pin' } elseif ($Cpu -ge 0) { "_cpu$Cpu" } else { '_base' })
$names = 'LARECOMP_HIDDEN', 'LARECOMP_AUDIO_GAIN', 'LARECOMP_NO_LAUNCHER', 'LARECOMP_TAIKO_HZ', 'LARECOMP_PIN_BY_CORE'
$saved = @{}
foreach ($n in $names) { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }
$ok = 0; $bad = @()
try {
    $env:LARECOMP_HIDDEN = '1'; $env:LARECOMP_AUDIO_GAIN = '0'; $env:LARECOMP_NO_LAUNCHER = '1'; $env:LARECOMP_TAIKO_HZ = "$Hz"
    if ($PinByCore) { $env:LARECOMP_PIN_BY_CORE = '1' } else { Remove-Item Env:LARECOMP_PIN_BY_CORE -ErrorAction SilentlyContinue }
    for ($i = 1; $i -le $Runs; $i++) {
        $log = Join-Path $out "bootstat_${label}_$i.log"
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
        if (-not $p.HasExited) { Stop-Process $p -Force }
        $p.WaitForExit()
        $crash = Select-String -Path $log -Pattern '^\*\*\* exception' -Quiet
        if ($booted -and -not $crash) { $ok++; Remove-Item $log, "$log.out" -ErrorAction SilentlyContinue }
        else { $bad += $i; Remove-Item "$log.out" -ErrorAction SilentlyContinue }
        "run $i/$Runs : " + $(if ($booted -and -not $crash) { 'booted' } else { 'DID NOT BOOT' + $(if ($crash) { ' (crash)' } else { '' }) })
    }
} finally {
    foreach ($n in $names) { if ($null -eq $saved[$n]) { Remove-Item "Env:$n" -ErrorAction SilentlyContinue } else { Set-Item "Env:$n" $saved[$n] } }
}
"RESULT $label : $ok of $Runs booted; did not boot: " + $(if ($bad) { $bad -join ', ' } else { 'none' })
