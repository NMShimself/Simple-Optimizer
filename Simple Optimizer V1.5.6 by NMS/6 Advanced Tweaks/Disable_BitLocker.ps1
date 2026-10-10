# SCRIPT RUN AS ADMIN
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]"Administrator")) {
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$Host.UI.RawUI.WindowTitle = "BitLocker Settings (Administrator)"
$Host.UI.RawUI.BackgroundColor = "Black"
$Host.PrivateData.ProgressBackgroundColor = "Black"
$Host.PrivateData.ProgressForegroundColor = "White"
Clear-Host

Write-Host "1. BitLocker: Off (Recommended)"
Write-Host "2. BitLocker: On"
Write-Host "0. Exit"
Write-Host ""
Write-Host "Select option: " -NoNewline

while ($true) {
    # Use ReadKey for instant interaction without pressing Enter
    $keyInfo = [Console]::ReadKey($true)
    $choice = $keyInfo.KeyChar.ToString()
    
    if ($choice -match '^[0-2]$') {
        Write-Host $choice
        switch ($choice) {
            '0' {
                exit
            }
            '1' {
                Clear-Host
                Write-Host "BitLocker: Off..." -ForegroundColor Cyan

                # Disable bitlocker efficiently without slow pipeline overhead
                try {
                    $volumes = Get-BitLockerVolume -ErrorAction SilentlyContinue
                    if ($null -ne $volumes) {
                        foreach ($vol in $volumes) {
                            if ($vol.ProtectionStatus -eq "On" -or $vol.VolumeStatus -ne "FullyDecrypted") {
                                Write-Host "Disabling BitLocker on $($vol.MountPoint)..." -ForegroundColor Yellow
                                Disable-BitLocker -MountPoint $vol.MountPoint -ErrorAction SilentlyContinue | Out-Null
                            }
                        }
                    }
                }
                catch { }

                # Open settings
                Start-Process control.exe -ArgumentList "/name microsoft.bitlockerdriveencryption"
                exit
            }
            '2' {
                Clear-Host
                Write-Host "BitLocker: On..." -ForegroundColor Cyan

                # Open settings
                Start-Process control.exe -ArgumentList "/name microsoft.bitlockerdriveencryption"
                exit
            }
        }
    }
}