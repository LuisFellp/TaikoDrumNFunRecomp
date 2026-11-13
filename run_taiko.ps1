# Dev helper: run the Taiko build for N seconds with the log in run1.err, then stop it. Usage: .\run_taiko.ps1 [seconds]
param([switch]$Visible, [int]$Seconds = 35, [string]$Game = 'C:\Users\luis1\taikorecomp\dump-console\taikodnf')
$repo = $PSScriptRoot
Set-Location $repo
$env:PATH = 'C:\msys64\ucrt64\bin;C:\msys64\usr\bin;' + $env:PATH
$env:LARECOMP_NO_LAUNCHER = '1'
if (-not $Visible) { $env:LARECOMP_HIDDEN = '1' }  # (test runs never put a window on the screen; -Visible shows it)
Remove-Item "$repo\run1.out", "$repo\run1.err" -ErrorAction SilentlyContinue
$p = Start-Process -FilePath "$repo\build\lasrecomp.exe" -ArgumentList '--play', $Game -WorkingDirectory $repo -PassThru -WindowStyle Hidden `
    -RedirectStandardOutput "$repo\run1.out" -RedirectStandardError "$repo\run1.err"
Start-Sleep -Seconds $Seconds
if (-not $p.HasExited) { "still running after ${Seconds}s"; Stop-Process -Id $p.Id -Force } else { "exited code $($p.ExitCode)" }
$l = Get-Content "$repo\run1.err"
"stderr lines: $($l.Count)"
