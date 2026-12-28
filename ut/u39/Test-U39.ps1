# Run from the extracted folder. Temporary boot only.
$ErrorActionPreference = 'Stop'
$fb = Join-Path $PSScriptRoot 'fastboot.exe'
if (!(Test-Path $fb -PathType Leaf)) { $fb = Join-Path $HOME 'fastboot.exe' }
if (!(Test-Path $fb -PathType Leaf)) { $fb = (Get-Command fastboot.exe -CommandType Application).Source }
$img = Join-Path $PSScriptRoot 'lmi-u39d-ram-probe.img'
if ((Get-FileHash $img -Algorithm SHA256).Hash -ne '@HASH@') { throw 'STOP image mismatch' }
function Read-FastbootInfo([string]$Arguments) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $fb
    $psi.Arguments = $Arguments
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($psi)
    $o = $p.StandardOutput.ReadToEndAsync()
    $e = $p.StandardError.ReadToEndAsync()
    if (!$p.WaitForExit(12000)) { $p.Kill(); throw 'STOP timeout' }
    if ($p.ExitCode -ne 0) { throw 'STOP fastboot query failed' }
    return ($o.Result + "`n" + $e.Result)
}
$rows = @((Read-FastbootInfo 'devices') -split "\r?\n" | Where-Object { $_ -match '\S' })
if ($rows.Count -ne 1 -or $rows[0] -notmatch '^([A-Za-z0-9._-]+)\s+fastboot\s*$') { throw 'STOP expected one phone' }
$sn = $Matches[1]
if ((Read-FastbootInfo "-s $sn getvar product") -notmatch '(?m)^\s*(?:\(bootloader\)\s*)?product:\s*lmi\s*$') { throw 'STOP expected lmi' }
if ((Read-FastbootInfo "-s $sn getvar is-userspace") -notmatch '(?m)^\s*(?:\(bootloader\)\s*)?is-userspace:\s*no\s*$') { throw 'STOP expected bootloader fastboot' }
Write-Host 'LMI RAM probe only. No desktop. Watching USB for 150 seconds.'
& $fb -s $sn boot $img
if ($LASTEXITCODE -ne 0) { throw 'STOP boot failed. Do not flash.' }
$end = (Get-Date).AddSeconds(150)
while ((Get-Date) -lt $end) {
    $ids = (Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue).InstanceId
    foreach ($id in $ids) {
        if ($id -match '^USB\\VID_1D6B&PID_0104\\(LMI39DS[0-9]{2}U[01]E[0-9]{3}K[0-9]{2}F[0-9A-F]{8}H[01]R[0-9]{3}C[012])$') {
            Write-Host "USB RESULT $($Matches[1]) - wait for normal reboot"
            return
        }
    }
    Start-Sleep -Seconds 2
}
Write-Host 'USB RESULT UNKNOWN - do not flash or retry automatically'
