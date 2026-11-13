# Dev helper: N short runs of the Taiko build, one line each: did it hang / crash, and how far it got.
# Usage: .\batch_taiko.ps1 [runs] [seconds]   (audio muted; hang dump after 8 s of no progress)
param([switch]$Visible, [int]$Runs = 6, [int]$Seconds = 22, [string]$Game = 'C:\Users\luis1\taikorecomp\dump-console\taikodnf', [long]$Affinity = 0)
$repo = $PSScriptRoot
Set-Location $repo
$env:PATH = 'C:\msys64\ucrt64\bin;C:\msys64\usr\bin;' + $env:PATH
$env:LARECOMP_NO_LAUNCHER = '1'; $env:LARECOMP_NO_AUDIO = '1'; $env:LARECOMP_HANG_DUMP = '8'
if (-not $Visible) { $env:LARECOMP_HIDDEN = '1' }  # (test runs never put a window on the screen; -Visible shows it)
for ($i = 1; $i -le $Runs; $i++) {
    $err = "$repo\batch_$i.err"
    $p = Start-Process -FilePath "$repo\build\lasrecomp.exe" -ArgumentList '--play', $Game -WorkingDirectory $repo -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput "$repo\batch_$i.out" -RedirectStandardError $err
    if ($Affinity -gt 0) { Start-Sleep -Milliseconds 300; $p.ProcessorAffinity = [IntPtr]$Affinity }
    Start-Sleep -Seconds $Seconds
    $state = if ($p.HasExited) { "EXITED code $($p.ExitCode)" } else { 'alive' }
    if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force }
    $l = Get-Content $err
    $hang = @($l | Where-Object { $_ -like '*[[]hang] =====*' }).Count
    $crash = @($l | Where-Object { $_ -match 'exception c0|\[crash\]|FATAL' }).Count
    $vk = $l | Where-Object { $_ -like '*[[]vk] t=*' } | Select-Object -Last 1
    $draws = if ($vk -match '\((\d+) draws') { $Matches[1] } else { '-' }
    $reads = ($l | Where-Object { $_ -like '*romfs reads*' } | Select-Object -Last 1) -replace '.*reads: ', ''
    "run $i : $state | hang dumps $hang | crash lines $crash | draws $draws | romfs $reads"
}
$env:LARECOMP_NO_AUDIO = $null; $env:LARECOMP_HANG_DUMP = $null
