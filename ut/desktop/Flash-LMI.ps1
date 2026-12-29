[CmdletBinding()]
param([switch]$EraseUserdata)
$ErrorActionPreference = 'Stop'
if (!$EraseUserdata) {
    throw 'This install ERASES ALL phone userdata. Back up first, then run this script with -EraseUserdata.'
}
Set-Location -LiteralPath $PSScriptRoot
$candidates = @((Join-Path $PSScriptRoot 'fastboot.exe'), (Join-Path $HOME 'fastboot.exe'))
$fb = $candidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
if (!$fb) { $fb = (Get-Command fastboot.exe -ErrorAction Stop).Source }
foreach ($line in Get-Content -LiteralPath (Join-Path $PSScriptRoot 'SHA256SUMS')) {
    if ($line -notmatch '^([0-9a-fA-F]{64})  ([A-Za-z0-9._-]+)$') { throw 'Invalid checksum manifest' }
    $expected = $Matches[1]
    $file = Join-Path $PSScriptRoot $Matches[2]
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $expected) { throw "SHA256 mismatch: $file" }
}
foreach ($name in @('boot.img','userdata.img')) {
    if (!(Test-Path -LiteralPath $name -PathType Leaf)) { throw "Missing $name" }
}
if ((Get-Item -LiteralPath 'boot.img').Length -ge 134217728) { throw 'Boot image too large' }
$stream = [IO.File]::OpenRead((Join-Path $PSScriptRoot 'userdata.img'))
try {
    $header = New-Object byte[] 28
    if ($stream.Read($header,0,28) -ne 28 -or [BitConverter]::ToUInt32($header,0) -ne 3978755898) { throw 'userdata.img must be an Android sparse image' }
    $expanded = [uint64][BitConverter]::ToUInt32($header,12) * [uint64][BitConverter]::ToUInt32($header,16)
} finally { $stream.Dispose() }
$devices = @(& $fb devices | Where-Object { $_ -match '\S' })
if ($LASTEXITCODE -ne 0 -or $devices.Count -ne 1 -or $devices[0] -notmatch '^([A-Za-z0-9._-]+)\s+fastboot\s*$') {
    throw 'Connect exactly one phone in bootloader FASTBOOT mode'
}
$sn = $Matches[1]
function Get-BootVariable([string]$Key) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $fb
    $psi.Arguments = "-s $sn getvar $Key"
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($psi)
    $stdout = $p.StandardOutput.ReadToEndAsync()
    $stderr = $p.StandardError.ReadToEndAsync()
    if (!$p.WaitForExit(15000)) { $p.Kill(); throw 'fastboot getvar timeout' }
    $reply = $stdout.Result + [Environment]::NewLine + $stderr.Result
    $pattern = '(?m)^\s*(?:\(bootloader\)\s*)?' + [regex]::Escape($Key) + ':\s*(\S+)\s*$'
    if ($p.ExitCode -ne 0 -or $reply -notmatch $pattern) { throw "Cannot read bootloader variable: $Key" }
    return $Matches[1]
}
if ((Get-BootVariable 'product') -ne 'lmi') { throw 'This package is only for lmi' }
if ((Get-BootVariable 'is-userspace') -ne 'no') { throw 'Use bootloader FASTBOOT, not fastbootd' }
if ((Get-BootVariable 'unlocked') -ne 'yes') { throw 'Bootloader must already be unlocked' }
$capacityText = Get-BootVariable 'partition-size:userdata'
$capacity = if ($capacityText -match '^0x[0-9a-fA-F]+$') { [Convert]::ToUInt64($capacityText.Substring(2),16) } else { [uint64]$capacityText }
if ($capacity -ne 114898743296 -or $expanded -gt $capacity) { throw 'Unsupported userdata capacity; this build targets the verified 128 GB lmi layout' }
Write-Host 'Verified lmi. Erasing ALL userdata, installing userdata and boot. Keep the USB cable connected.' -ForegroundColor Yellow
& $fb -s $sn erase userdata
if ($LASTEXITCODE -ne 0) { throw 'Erase failed. No image was flashed.' }
& $fb -s $sn flash userdata (Join-Path $PSScriptRoot 'userdata.img')
if ($LASTEXITCODE -ne 0) { throw 'userdata flash failed. Stay in FASTBOOT and use the paired B19 recovery package.' }
& $fb -s $sn flash boot (Join-Path $PSScriptRoot 'boot.img')
if ($LASTEXITCODE -ne 0) { throw 'boot flash failed. Stay in FASTBOOT and use the paired B19 recovery package.' }
& $fb -s $sn reboot
if ($LASTEXITCODE -ne 0) { throw 'Images written. Automatic reboot failed; reboot manually with Power.' }
Write-Host 'Installation written. First boot may take up to 10 minutes. Do not relock the bootloader.' -ForegroundColor Green
