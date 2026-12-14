# Unit test for the card writer's copy/verify logic (tools/R36Disk.cs),
# using ordinary temporary FILES only. No disk is opened.
$ErrorActionPreference = 'Stop'
Add-Type -Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'R36Disk.cs')
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("r36disk-test-" + [guid]::NewGuid())
New-Item -ItemType Directory $tmp | Out-Null
$fails = 0
function Check($name, $cond) {
  if ($cond) { Write-Host "ok   $name" } else { Write-Host "FAIL $name" -ForegroundColor Red; $script:fails++ }
}
try {
  $rng = New-Object Random 36
  $sizes = @(512, 4096, (1048576 + 512), (3 * [R36Disk]::Chunk + 777), (9 * [R36Disk]::Chunk))
  foreach ($size in $sizes) {
    $img = Join-Path $tmp "img-$size.bin"; $dst = Join-Path $tmp "dst-$size.bin"
    $bytes = New-Object byte[] $size; $rng.NextBytes($bytes)
    [IO.File]::WriteAllBytes($img, $bytes)
    # destination pre-filled with 0xEE to detect unwritten areas, larger than image (like a card)
    $fill = New-Object byte[] ($size + 3 * 1048576); for ($i = 0; $i -lt $fill.Length; $i++) { $fill[$i] = 0xEE }
    [IO.File]::WriteAllBytes($dst, $fill)
    $order = New-Object System.Collections.Generic.List[long]
    $s = [IO.File]::OpenRead($img); $d = [IO.File]::Open($dst, 'Open', 'ReadWrite')
    try { $n = [R36Disk]::CopyImage($s, $d, [Action[long]]{ param($p) $order.Add($p) }) } finally { $s.Dispose(); $d.Dispose() }
    $out = [IO.File]::ReadAllBytes($dst)
    $same = $true; for ($i = 0; $i -lt $size; $i++) { if ($out[$i] -ne $bytes[$i]) { $same = $false; break } }
    Check "size $size : copied bytes identical" $same
    Check "size $size : returned length" ($n -eq $size)
    $padEnd = [int]([math]::Ceiling($size / 512) * 512)
    $padOk = $true; for ($i = $size; $i -lt $padEnd; $i++) { if ($out[$i] -ne 0) { $padOk = $false } }
    Check "size $size : tail zero-padded to 512" $padOk
    Check "size $size : nothing written past image" ($out[$padEnd] -eq 0xEE)
    $want = (Get-FileHash -Algorithm SHA256 $img).Hash.ToLower()
    $d = [IO.File]::OpenRead($dst)
    try { $got = [R36Disk]::HashPrefix($d, $size, $null) } finally { $d.Dispose() }
    Check "size $size : read-back SHA-256 matches image" ($got -eq $want)
  }
  # a corrupted byte must be detected
  $img = Join-Path $tmp "img-4096.bin"; $dst = Join-Path $tmp "dst-4096.bin"
  $b = [IO.File]::ReadAllBytes($dst); $b[2000] = $b[2000] -bxor 1; [IO.File]::WriteAllBytes($dst, $b)
  $d = [IO.File]::OpenRead($dst)
  try { $got = [R36Disk]::HashPrefix($d, 4096, $null) } finally { $d.Dispose() }
  Check "corruption detected by verify" ($got -ne (Get-FileHash -Algorithm SHA256 $img).Hash.ToLower())
} finally {
  Remove-Item -Recurse -Force $tmp
}
if ($fails) { Write-Host "$fails FAILED" -ForegroundColor Red; exit 1 } else { Write-Host "ALL PASSED" -ForegroundColor Green }
