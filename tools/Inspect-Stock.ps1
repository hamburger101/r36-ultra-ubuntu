<#
.SYNOPSIS
  Runs the READ-ONLY inspection script on the R36 Ultra's stock firmware over SSH
  and saves the output on this PC.

.DESCRIPTION
  * The handheld must be running its stock system, on the same Wi-Fi as the PC,
    with SSH enabled in its settings.
  * You type the SSH password yourself when ssh asks (stock EmuELEC default is
    usually "emuelec"; check your device's settings or manual).
  * Nothing is written on the handheld. The only file created is the report
    in docs\stock\ on this PC.

.EXAMPLE
  .\tools\Inspect-Stock.ps1 -DeviceIp 192.168.1.50
#>
param(
  [Parameter(Mandatory = $true)][string]$DeviceIp,
  [string]$User = 'root',
  [int]$CaptureSeconds = 60
)
$ErrorActionPreference = 'Stop'
if ($DeviceIp -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { throw "DeviceIp must look like 192.168.1.50" }
if ($User -notmatch '^[a-z_][a-z0-9_-]*$') { throw "Invalid user name" }

$root   = Split-Path -Parent $PSScriptRoot
$script = Join-Path $PSScriptRoot 'inspect-stock.sh'
$outDir = Join-Path $root 'docs\stock'
New-Item -ItemType Directory -Force $outDir | Out-Null
$stamp  = Get-Date -Format 'yyyyMMdd-HHmmss'
$out    = Join-Path $outDir "inspect-$stamp.txt"

Write-Host "Connecting to $User@$DeviceIp. If asked 'Are you sure you want to continue connecting', type yes."
Write-Host "Then type the device's SSH password (it is not shown while typing)."
Write-Host "After about a minute you will be asked to press every button and move both sticks for $CaptureSeconds seconds."
Write-Host ""

# cmd /c is used so the script is streamed byte-for-byte (Unix line endings) to the device.
$cmd = "ssh -o ConnectTimeout=10 $User@$DeviceIp `"CAPTURE_SECONDS=$CaptureSeconds sh -s`" < `"$script`" > `"$out`""
cmd /c $cmd
$code = $LASTEXITCODE

$size = (Get-Item $out).Length
Write-Host ""
Write-Host "Saved $size bytes to $out (ssh exit code $code)."
if ($size -lt 1000) { Write-Warning "The report is very small - the connection or login probably failed." }
