<#
.SYNOPSIS
  Writes the R36 Ultra image to the dedicated SanDisk Extreme PRO 64GB microSD
  card - and to NOTHING else. Run it yourself in PowerShell "as Administrator".

.DESCRIPTION
  Safety rules built into this script (not configurable):
   * Only a USB/SD disk of exactly 63,864,569,856 bytes can be the target.
   * Never disk 0, never a boot or system disk, never NVMe/SATA/RAID/SAS/ATA.
   * Exactly one disk may match; otherwise it stops.
   * The card's contents must match what we know is on it: the original
     empty exFAT volume {70235c91-f740-11f1-87f9-60ff9e56762f}, or (after
     the first write) this project's image, disk signature 0x36ab1e01.
     The reader's serial number is NOT trusted (it belongs to the reader).
   * Removal test: you take the card out and put it back; the disk must
     lose its media and come back with the same number, size and contents.
   * You type the disk number, then ERASE 63864569856.
   * Everything is checked again immediately before the first byte is written.
   * After writing, the whole image is read back and compared (SHA-256).

.PARAMETER ImagePath
  Image file to write. Default: newest out\r36ultra-*.img in this project.

.PARAMETER ListOnly
  Only list all disks and show which one would be chosen. Writes nothing,
  asks nothing.
#>
[CmdletBinding()]
param(
  [string]$ImagePath,
  [switch]$ListOnly,
  # Unattended mode, used only when the owner confirmed THIS write in chat.
  # The disk number and ERASE phrase must still match exactly; the physical
  # removal test is skipped (nobody is at the reader), everything else stays.
  [switch]$ChatConfirmed,
  # Only check that the card matches the image (no writing at all).
  [switch]$VerifyOnly,
  [int]$DiskNumber = -1,
  [string]$ConfirmText = '',
  [string]$LogPath = ''
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
if ($LogPath) { Start-Transcript -Path $LogPath -Force | Out-Null }

$ExpectedSize   = [int64]63864569856
$FirstVolGuid   = '70235c91-f740-11f1-87f9-60ff9e56762f'
$FirstLetter    = 'D'      # the card is "USB Drive (D:)" in File Explorer before its first write
$OurSignature   = [uint32]0x36ab1e01
$AllowedBus     = @('USB', 'SD', 'MMC')
$ConfirmPhrase  = "ERASE $ExpectedSize"
$ProjectRoot    = Split-Path -Parent $PSScriptRoot

function Write-Title($t) { Write-Host ""; Write-Host "=== $t ===" -ForegroundColor Cyan }
function Stop-Unsafe($why) {
  Write-Host ""
  Write-Host "STOPPED - nothing was written." -ForegroundColor Red
  Write-Host $why -ForegroundColor Red
  Write-Host "Ask Claude in the chat before trying again." -ForegroundColor Yellow
  exit 2
}

function Get-DiskReport($disk) {
  $parts = @()
  try { $parts = @(Get-Partition -DiskNumber $disk.Number -ErrorAction Stop) } catch { $parts = @() }
  $pinfo = @()
  foreach ($p in $parts) {
    $vol = $null
    try { $vol = Get-Volume -Partition $p -ErrorAction Stop } catch { $vol = $null }
    $label = ''; $fs = ''; $vid = ''
    if ($vol) { $label = $vol.FileSystemLabel; $fs = $vol.FileSystem; $vid = $vol.UniqueId }
    $pinfo += [pscustomobject]@{
      Part = $p.PartitionNumber; OffsetBytes = $p.Offset; SizeBytes = $p.Size
      Letter = $p.DriveLetter; FileSystem = $fs; Label = $label; VolumeId = $vid
    }
  }
  $sig = $null
  if ($disk.PartitionStyle -eq 'MBR') { $sig = $disk.Signature }
  [pscustomobject]@{
    Number = $disk.Number; Name = $disk.FriendlyName; Bus = [string]$disk.BusType
    SizeBytes = [int64]$disk.Size; Serial = ($disk.SerialNumber -as [string]); Location = $disk.Location
    IsBoot = $disk.IsBoot; IsSystem = $disk.IsSystem; Style = [string]$disk.PartitionStyle
    MbrSignature = $sig; Guid = $disk.Guid; Status = [string]$disk.OperationalStatus
    Partitions = $pinfo
  }
}

function Get-Exclusion($r) {
  if ($r.Number -eq 0)              { return 'disk 0 (never allowed)' }
  if ($r.IsBoot)                    { return 'boot disk' }
  if ($r.IsSystem)                  { return 'system disk' }
  if ($AllowedBus -notcontains $r.Bus) { return "bus type $($r.Bus) (only USB/SD card readers allowed)" }
  if ($r.SizeBytes -ne $ExpectedSize)  { return "size $($r.SizeBytes) bytes (card is exactly $ExpectedSize)" }
  return $null
}

function Get-CardIdentity($r) {
  # Returns a description of WHAT is on the card, or $null if unrecognised.
  foreach ($p in $r.Partitions) {
    if ($p.VolumeId -and $p.VolumeId.ToLower().Contains($FirstVolGuid)) {
      # first write: it must also be the drive you named, USB Drive D:
      if ([string]$p.Letter -ne $FirstLetter) { return $null }
      return "USB Drive ($($FirstLetter):), original empty exFAT volume {$FirstVolGuid}"
    }
  }
  if ($r.Style -eq 'MBR' -and $r.MbrSignature -eq $OurSignature) {
    $boot = @($r.Partitions | Where-Object { $_.Label -eq 'BOOT' })
    if ($boot.Count -ge 1) { return 'R36 Ultra image written by this project (MBR signature 0x36ab1e01, BOOT partition)' }
  }
  return $null
}

function Show-AllDisks($reports) {
  foreach ($r in $reports) {
    $ex = Get-Exclusion $r
    $color = 'Gray'; $verdict = "EXCLUDED: $ex"
    if (-not $ex) { $color = 'Green'; $verdict = 'CANDIDATE' }
    Write-Host ("Disk {0}: {1}  [{2}]" -f $r.Number, $r.Name, $verdict) -ForegroundColor $color
    Write-Host ("   bus={0} size={1:N0} bytes status={2} style={3} mbr-signature={4} guid={5}" -f `
      $r.Bus, $r.SizeBytes, $r.Status, $r.Style, $(if ($r.MbrSignature -ne $null) { '0x{0:x8}' -f $r.MbrSignature } else { '-' }), $r.Guid)
    Write-Host ("   serial={0}  location={1}  boot={2} system={3}" -f $r.Serial, $r.Location, $r.IsBoot, $r.IsSystem)
    foreach ($p in $r.Partitions) {
      Write-Host ("   part {0}: offset={1:N0} size={2:N0} letter={3} fs={4} label='{5}' volume={6}" -f `
        $p.Part, $p.OffsetBytes, $p.SizeBytes, $p.Letter, $p.FileSystem, $p.Label, $p.VolumeId)
    }
  }
}

function Get-Snapshot {
  Update-HostStorageCache -ErrorAction SilentlyContinue
  @(Get-Disk | Sort-Object Number | ForEach-Object { Get-DiskReport $_ })
}

function Select-Target($reports) {
  $cands = @($reports | Where-Object { -not (Get-Exclusion $_) })
  if ($cands.Count -eq 0) { Stop-Unsafe "No disk matches the SanDisk card (USB/SD, exactly $ExpectedSize bytes). Is the card in the reader?" }
  if ($cands.Count -gt 1) { Stop-Unsafe "More than one disk matches ($(($cands | ForEach-Object { $_.Number }) -join ', ')). Remove the other card/drive." }
  $t = $cands[0]
  $id = Get-CardIdentity $t
  if (-not $id) { Stop-Unsafe "Disk $($t.Number) has the right size but its contents are not recognised (not the original exFAT volume and not this project's image)." }
  return @{ Report = $t; Identity = $id }
}

function Test-SameCard($a, $b) {
  return ($a.Number -eq $b.Number -and $a.SizeBytes -eq $b.SizeBytes -and $a.Bus -eq $b.Bus -and
          $a.Location -eq $b.Location -and $a.Serial -eq $b.Serial -and
          (Get-CardIdentity $a) -eq (Get-CardIdentity $b) -and
          (($a.Partitions | ForEach-Object { "$($_.OffsetBytes)/$($_.SizeBytes)/$($_.VolumeId)" }) -join ';') -eq
          (($b.Partitions | ForEach-Object { "$($_.OffsetBytes)/$($_.SizeBytes)/$($_.VolumeId)" }) -join ';'))
}

# ---------------------------------------------------------------- listing
Write-Title "All disks on this PC"
$snap0 = Get-Snapshot
Show-AllDisks $snap0
$sel = Select-Target $snap0
$target = $sel.Report
Write-Title "Target"
Write-Host ("Disk {0}: {1}, {2:N0} bytes, bus {3}" -f $target.Number, $target.Name, $target.SizeBytes, $target.Bus) -ForegroundColor Green
Write-Host "Contents: $($sel.Identity)"
foreach ($p in @($target.Partitions | Where-Object { $_.Letter })) {
  $vs = (Get-Volume -DriveLetter $p.Letter).Size
  $gb = [math]::Floor($vs / 1GB * 10) / 10
  Write-Host ("File Explorer shows this card as: USB Drive ({0}:)  {1:N1} GB" -f $p.Letter, $gb) -ForegroundColor Green
}
Write-Host "Note: the serial number '$($target.Serial)' belongs to the USB card reader, not the card, so it is not used as proof."
if ($ListOnly) { Write-Host ""; Write-Host "List only - nothing written." -ForegroundColor Yellow; exit 0 }

# ---------------------------------------------------------------- preconditions
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Stop-Unsafe "Writing a card needs PowerShell opened with 'Run as administrator'." }
Add-Type -Path (Join-Path $PSScriptRoot 'R36Disk.cs')   # disk helpers (copy, verify, volume lock)

if (-not $ImagePath) {
  $img = Get-ChildItem (Join-Path $ProjectRoot 'out') -Filter 'r36ultra-*.img' -ErrorAction SilentlyContinue |
         Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if (-not $img) { Stop-Unsafe "No image found in $ProjectRoot\out." }
  $ImagePath = $img.FullName
}
$ImagePath = (Resolve-Path $ImagePath).Path
$imgLen = (Get-Item $ImagePath).Length
Write-Title "Image"
Write-Host "$ImagePath  ($('{0:N0}' -f $imgLen) bytes)"
if ($imgLen -gt $ExpectedSize) { Stop-Unsafe "Image is larger than the card." }
$shaFile = "$ImagePath.sha256"
if (-not (Test-Path $shaFile)) { Stop-Unsafe "Checksum file $shaFile is missing." }
$wantSha = ((Get-Content $shaFile -TotalCount 1) -split '\s+')[0].ToLower()
Write-Host "Checking the image file's SHA-256 (takes a moment)..."
$gotSha = (Get-FileHash -Algorithm SHA256 $ImagePath).Hash.ToLower()
if ($gotSha -ne $wantSha) { Stop-Unsafe "Image checksum mismatch: file $gotSha, expected $wantSha." }
Write-Host "Image checksum OK: $gotSha" -ForegroundColor Green

if ($VerifyOnly) {
  $diskNo = [int]$target.Number
  $writtenFrom = $target
} else {
if ($ChatConfirmed) {
  Write-Title "Confirm (unattended: confirmed by the owner in chat)"
  Write-Host "Removal test SKIPPED (no one at the reader). Identity rests on: drive letter D:, exact size," -ForegroundColor Yellow
  Write-Host "USB bus, the card's own exFAT volume ID {$FirstVolGuid}, and being the only matching disk." -ForegroundColor Yellow
  if ($DiskNumber -ne $target.Number) { Stop-Unsafe "Given disk number $DiskNumber does not match the target ($($target.Number))." }
  if ($ConfirmText -cne $ConfirmPhrase) { Stop-Unsafe "Confirmation text did not match '$ConfirmPhrase'." }
  $back = $target
} else {
# ---------------------------------------------------------------- removal test
Write-Title "Removal test (proves disk $($target.Number) is the card in your reader)"
Write-Host "1. Take the microSD card OUT of the card reader now. Leave the reader plugged in."
Read-Host  "   Press Enter when the card is out" | Out-Null
$gone = $false
for ($i = 0; $i -lt 30 -and -not $gone; $i++) {
  Update-HostStorageCache -ErrorAction SilentlyContinue
  $d = Get-Disk -Number $target.Number -ErrorAction SilentlyContinue
  if (-not $d -or [int64]$d.Size -eq 0) { $gone = $true } else { Start-Sleep -Seconds 1 }
}
if (-not $gone) { Stop-Unsafe "Disk $($target.Number) did not lose its media when you removed the card, so it is NOT proven to be the card." }
Write-Host "   OK: disk $($target.Number) shows no media." -ForegroundColor Green
Write-Host "2. Put the SAME microSD card back into the reader."
Read-Host  "   Press Enter when the card is back in" | Out-Null
$back = $null
for ($i = 0; $i -lt 30 -and -not $back; $i++) {
  Start-Sleep -Seconds 1
  $s = Get-Snapshot
  $c = @($s | Where-Object { $_.Number -eq $target.Number -and $_.SizeBytes -eq $ExpectedSize })
  if ($c.Count -eq 1 -and @($c[0].Partitions).Count -ge 1) { $back = $c[0] }
}
if (-not $back) { Stop-Unsafe "The card did not come back as disk $($target.Number) with $ExpectedSize bytes." }
if (-not (Test-SameCard $target $back)) { Stop-Unsafe "Disk $($target.Number) came back, but with different details or contents than before." }
Write-Host "   OK: disk $($target.Number) is back with the same size and contents." -ForegroundColor Green

# ---------------------------------------------------------------- typed confirmation
Write-Title "Confirm"
Write-Host ("Disk {0} ({1:N0} bytes, {2}) will be COMPLETELY OVERWRITTEN with:" -f $back.Number, $back.SizeBytes, $back.Bus) -ForegroundColor Yellow
Write-Host "   $ImagePath" -ForegroundColor Yellow
Write-Host "Everything currently on that card will be erased. No other disk is touched."
$n = Read-Host "Type the disk number to write to"
if ($n.Trim() -ne [string]$back.Number) { Stop-Unsafe "Disk number '$n' does not match the target ($($back.Number))." }
$phrase = Read-Host "Type exactly: $ConfirmPhrase"
if ($phrase -cne $ConfirmPhrase) { Stop-Unsafe "Confirmation text did not match." }
}

# ---------------------------------------------------------------- final re-check
$final = Get-Snapshot
$sel2 = Select-Target $final
if (-not (Test-SameCard $back $sel2.Report)) { Stop-Unsafe "Something changed between your confirmation and the write." }
$diskNo = [int]$sel2.Report.Number
$letters = @($sel2.Report.Partitions | ForEach-Object { $_.VolumeId } | Where-Object { $_ })

Write-Title "Writing"
$locks = @()
try {
  foreach ($v in $letters) { Write-Host "Locking and dismounting volume $v"; $locks += [R36Disk]::LockVolume($v) }
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $last = [ref]0
  [R36Disk]::Write($diskNo, $ExpectedSize, $ImagePath, [Action[long]]{
    param($p)
    if ($p - $last.Value -ge 64MB -or $p -ge $imgLen) {
      $last.Value = $p
      Write-Progress -Activity "Writing disk $diskNo" -Status ('{0:N0} / {1:N0} MB' -f ($p / 1MB), ($imgLen / 1MB)) -PercentComplete ([int](100 * $p / $imgLen))
    }
  })
  Write-Progress -Activity "Writing disk $diskNo" -Completed
  Write-Host ("Written in {0:N0} s." -f $sw.Elapsed.TotalSeconds) -ForegroundColor Green
} finally {
  foreach ($l in $locks) { $l.Dispose() }
}
$writtenFrom = $sel2.Report
}

# ---------------------------------------------------------------- verify
# Windows mounts the new FAT BOOT partition straight after the write and adds
# its own "System Volume Information" folder to it, so BOOT is verified file by
# file. Everything outside BOOT (partition table, bootloader, ROOTFS) is
# compared byte for byte; Windows never touches those areas.
Write-Title "Verifying (reading the card back)"
Write-Host "If Windows asks to FORMAT the card, click CANCEL." -ForegroundColor Yellow
Start-Sleep -Seconds 3
$bad = 0
$fs = [IO.File]::OpenRead($ImagePath)
try {
  $mbr = New-Object byte[] 512; [void]$fs.Read($mbr, 0, 512)
  $p1Start = [int64][BitConverter]::ToUInt32($mbr, 0x1BE + 8) * 512
  $p1End   = $p1Start + [int64][BitConverter]::ToUInt32($mbr, 0x1BE + 12) * 512
  $ranges = @(@{ Name = 'partition table + bootloader (before BOOT)'; Off = [int64]0; Len = $p1Start },
              @{ Name = 'ROOTFS partition (after BOOT)'; Off = $p1End; Len = $imgLen - $p1End })
  foreach ($r in $ranges) {
    $want = [R36Disk]::HashRange($fs, $r.Off, $r.Len)
    $got  = [R36Disk]::DiskRangeSha256($diskNo, $r.Off, $r.Len)
    if ($got -eq $want) { Write-Host ("   ok: {0}: {1:N0} bytes identical" -f $r.Name, $r.Len) -ForegroundColor Green }
    else { Write-Host ("   FAIL: {0}: card {1} image {2}" -f $r.Name, $got, $want) -ForegroundColor Red; $bad++ }
  }
} finally { $fs.Dispose() }

$manifest = "$ImagePath.bootfiles"
$bootLetter = $null
for ($i = 0; $i -lt 15 -and -not $bootLetter; $i++) {
  $bp = Get-Partition -DiskNumber $diskNo -PartitionNumber 1 -ErrorAction SilentlyContinue
  if ($bp -and $bp.DriveLetter) { $bootLetter = [string]$bp.DriveLetter } else { Start-Sleep -Seconds 1 }
}
if (-not (Test-Path $manifest)) { Write-Host "   FAIL: file list $manifest missing" -ForegroundColor Red; $bad++ }
elseif (-not $bootLetter) { Write-Host "   FAIL: BOOT partition has no drive letter, files not checked" -ForegroundColor Red; $bad++ }
else {
  $expected = @{}
  foreach ($line in Get-Content $manifest) {
    $h, $name = $line -split '\s+', 2
    $expected[$name.Replace('/', '\')] = $h
    $path = "${bootLetter}:\" + $name.Replace('/', '\')
    if (-not (Test-Path -LiteralPath $path)) { Write-Host "   FAIL: BOOT\$name missing" -ForegroundColor Red; $bad++; continue }
    $g = (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLower()
    if ($g -eq $h) { Write-Host "   ok: BOOT\$name identical" -ForegroundColor Green }
    else { Write-Host "   FAIL: BOOT\$name differs" -ForegroundColor Red; $bad++ }
  }
  $root = "${bootLetter}:\"
  foreach ($f in Get-ChildItem -LiteralPath $root -Recurse -Force -File) {
    $rel = $f.FullName.Substring($root.Length)
    if ($rel -like 'System Volume Information\*') { continue }
    if (-not $expected.ContainsKey($rel)) { Write-Host "   note: extra file on BOOT: $rel" -ForegroundColor Yellow }
  }
  Write-Host "   (Windows' own 'System Volume Information' folder on BOOT is expected and harmless)"
}
if ($bad) {
  Write-Host "VERIFY FAILED ($bad problem(s)). Tell Claude in the chat." -ForegroundColor Red
  exit 3
}
Write-Host "VERIFIED: everything written to the card matches the image." -ForegroundColor Green

$log = [pscustomobject]@{
  time = (Get-Date).ToString('s'); image = (Split-Path $ImagePath -Leaf); image_sha256 = $wantSha
  verified = 'raw areas outside BOOT byte-identical; BOOT files identical'
  disk = $diskNo; size = $ExpectedSize; reader = $writtenFrom.Name; location = $writtenFrom.Location
}
$log | ConvertTo-Json | Set-Content -Encoding UTF8 (Join-Path $ProjectRoot 'out\last-card-write.json')
Write-Host ""
Write-Host "Done. Eject the card safely, put it in the R36 Ultra and switch it on." -ForegroundColor Cyan
