# Packs a zip for other people: build\dist\TaikoRecomp-<date>.zip. NO game code in it (no lasgame.dll, no generated\, no game
# files): their setup.ps1 builds the game code from their own files. Run `make GAME=taiko build/lasrecomp.exe build/lasgame.dll`
# first (the exe and its DLLs, and build\lasgame.dll.id for the library id the exe was built with).
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$b = Join-Path $repo 'build'
$name = "TaikoRecomp-$(Get-Date -Format yyyyMMdd)"
$dist = Join-Path $b "dist\$name"
Remove-Item (Join-Path $b 'dist') -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $dist | Out-Null

# the exe, its import library, every DLL next to it (copied there by the build) except the game code
Copy-Item (Join-Path $b 'lasrecomp.exe'), (Join-Path $b 'lasrecomp.dll.a') $dist
Get-ChildItem $b -Filter *.dll | Where-Object { $_.Name -ne 'lasgame.dll' } | Copy-Item -Destination $dist
# the library id the exe expects (the part before the game's build ID)
$id = (Get-Content (Join-Path $b 'lasgame.dll.id') -Raw).Trim()
Set-Content (Join-Path $dist 'gamelib.id') $id.Split('-')[0]

# the generator and what the game code is compiled against (same layout as the repository: tools\, runtime\)
$t = Join-Path $dist 'tools'
New-Item -ItemType Directory -Force "$t\rando", "$dist\runtime\hle", "$dist\runtime\game_addresses" | Out-Null
foreach ($f in 'gen.py', 'lifter.py', 'analyze.py', 'nso.py', 'passes.py', 'patches.py', 'patches_taiko.py', 'simd_c.py', 'game_addresses.py', 'gamelib_entry.c') {
    Copy-Item (Join-Path $repo "tools\$f") $t
}
Copy-Item (Join-Path $repo 'tools\rando\patch_variants.json') "$t\rando"
foreach ($f in 'cpu.h', 'simd.h', 'simd_fp.h', 'gamelib.h') { Copy-Item (Join-Path $repo "runtime\$f") "$dist\runtime" }
Copy-Item (Join-Path $repo 'runtime\hle\hle_symbols.txt') "$dist\runtime\hle"
Copy-Item (Join-Path $repo 'runtime\game_addresses\*') "$dist\runtime\game_addresses"
Copy-Item (Join-Path $PSScriptRoot 'dist\*') $dist
# the double-click launchers (scripts\dist\launcher.c; the rate is set at build time)
foreach ($hz in 60, 120) {
    & clang -O2 "-DHZ=$hz" (Join-Path $PSScriptRoot 'dist\launcher.c') (Join-Path $b 'rt\platform\windows_rc.o') -o (Join-Path $dist "Jogar-${hz}Hz.exe") -lshell32 -lole32 -luuid
    if ($LASTEXITCODE) { throw 'launcher build failed (clang on PATH?)' }
}
Remove-Item (Join-Path $dist 'launcher.c')
Move-Item "$dist\requirements.txt" $t -Force
Copy-Item (Join-Path $repo 'LICENSE') $dist

# nothing of the game, nothing of this machine
if (Get-ChildItem $dist -Recurse -Include lasgame.dll, *.nso, main, sdk, rtld -File) { throw 'game code or game files in the package' }
$me = [regex]::Escape($env:USERNAME)
$hits = Get-ChildItem $dist -Recurse -File | Where-Object { $_.Name -notmatch '\.dll$' } | Select-String -Pattern $me -List
if ($hits) { "paths of this machine inside: " + ($hits.Path -join ', ') }

$zip = Join-Path $b "dist\$name.zip"
Compress-Archive -Path $dist -DestinationPath $zip -CompressionLevel Optimal
"{0}  ({1:N0} MB)" -f $zip, ((Get-Item $zip).Length / 1MB)
