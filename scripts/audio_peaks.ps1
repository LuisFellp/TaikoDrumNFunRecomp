# Peak level per 5 s of what the game handed to the audio device (a raw 16-bit stereo 48 kHz file from LARECOMP_AUDOUT_WAV).
param([Parameter(Mandatory)] [string]$Path)
if (-not (Test-Path $Path)) { "no audio file: $Path"; return }
$bytes = [System.IO.File]::ReadAllBytes((Resolve-Path $Path).Path)  # (.NET resolves a relative path against the process folder, not this one)
$skip = 44  # (the file's header is written empty by the game)
$frame = 48000 * 4  # one second of stereo 16-bit
$secs = [math]::Floor(($bytes.Length - $skip) / $frame)
"audio handed to the device: $secs s"
$line = @(); $loud = 0
for ($s = 0; $s -lt $secs; $s += 5) {
    $peak = 0
    $end = [math]::Min($secs, $s + 5)
    for ($i = $skip + $s * $frame; $i -lt $skip + $end * $frame; $i += 2) {
        $v = [BitConverter]::ToInt16($bytes, $i); if ($v -lt 0) { $v = -$v }; if ($v -gt $peak) { $peak = $v }
    }
    if ($peak -gt 300) { $loud += $end - $s }
    $line += ("{0}s:{1:N0}%" -f $s, (100 * $peak / 32768))
}
$line -join '  '
"seconds with sound above 1% of full scale: $loud of $secs"
