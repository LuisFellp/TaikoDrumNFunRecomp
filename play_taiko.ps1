# Starts the Taiko build normally (no time limit). The log goes to taiko.log next to this script.
# Usage: .\play_taiko.ps1 [-Smooth] [path to a folder holding exefs and romfs]
#   -Smooth: frame generation in extrapolate mode: the game's own frame is shown at once (no added latency) and the
#            display's later refreshes (120/144/165/240 Hz...) show its motion carried on; compare with and without.
#   -Grid:   with -Smooth, also carry the game's own images on to their place on the refresh grid (experimental; compare by feel)
param([switch]$Smooth, [switch]$Grid, [string]$Game = 'C:\Users\luis1\taikorecomp\dump-console\taikodnf')
$repo = $PSScriptRoot
$env:PATH = 'C:\msys64\ucrt64\bin;C:\msys64\usr\bin;' + $env:PATH
$env:LARECOMP_NO_LAUNCHER = '1'
if ($Smooth) { $env:LARECOMP_INTERP = 'on'; $env:LARECOMP_INTERP_MODE = 'extrapolate' }
if ($Grid) { $env:LARECOMP_EXTRAP_GRID = '1' }
Set-Location $repo
& "$repo\build\lasrecomp.exe" --play $Game 2>&1 | Tee-Object -FilePath "$repo\taiko.log"
