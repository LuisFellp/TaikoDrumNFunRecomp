# Plays the game: .\jogar.ps1 -Game <folder with exefs and romfs> [-Hz 60|120]
# -Hz overrides the rate for this run (the setting `taiko_hz` in larecomp.ini is the permanent one; default 60).
# The log is lasrecomp.log next to the exe.
param(
    [Parameter(Mandatory)] [string]$Game,
    [ValidateSet(0, 60, 120)] [int]$Hz = 0
)
$root = $PSScriptRoot
if (-not (Test-Path (Join-Path $root 'lasgame.dll'))) { throw 'Run .\setup.ps1 first (it builds lasgame.dll from your game files).' }
$env:LARECOMP_NO_LAUNCHER = '1'
if ($Hz) { $env:LARECOMP_TAIKO_HZ = "$Hz" }
Set-Location $root
& (Join-Path $root 'lasrecomp.exe') --play (Resolve-Path $Game).Path
