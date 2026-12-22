<# :
@echo off
setlocal DisableDelayedExpansion
set "SIMPLE_OPTIMIZER_ENTRY=%~f0"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "$entry = $env:SIMPLE_OPTIMIZER_ENTRY; try { $identity = [Security.Principal.WindowsIdentity]::GetCurrent(); if (([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { & ([scriptblock]::Create([IO.File]::ReadAllText($entry))) } else { $child = Start-Process -FilePath $entry -Verb RunAs -Wait -PassThru -ErrorAction Stop; exit $child.ExitCode } } catch { Write-Error $_.Exception.Message; exit 1 }"
exit /b %errorlevel%

.NOTES
    Author         : NMShimself a.k.a NMS @NMShimself
    GitHub         : https://github.com/NMShimself
#>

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

				$errorMessages = @()
				try {
					$volumes = @(Get-BitLockerVolume -ErrorAction SilentlyContinue -ErrorVariable readErrors)
					foreach ($readError in $readErrors) {
						$errorMessages += "Could not read a volume: $($readError.Exception.Message)"
					}
					foreach ($vol in $volumes) {
						if ($vol.ProtectionStatus -eq "On" -or $vol.VolumeStatus -ne "FullyDecrypted") {
							Write-Host "Disabling BitLocker on $($vol.MountPoint)..." -ForegroundColor Yellow
							try {
								Disable-BitLocker -MountPoint $vol.MountPoint -ErrorAction Stop | Out-Null
							}
							catch {
								$errorMessages += "$($vol.MountPoint) $($_.Exception.Message)"
							}
						}
					}
				}
				catch {
					$errorMessages += $_.Exception.Message
				}

				if ($errorMessages.Count -gt 0) {
					Write-Host "`nBitLocker reported errors:" -ForegroundColor Red
					foreach ($message in ($errorMessages | Select-Object -Unique)) {
						Write-Host "  $message" -ForegroundColor Red
					}
					Write-Host "`nPress any key to open the BitLocker settings..." -ForegroundColor Gray
					$null = [Console]::ReadKey($true)
				}

				# Open settings
				Start-Process control.exe -ArgumentList "/name microsoft.bitlockerdriveencryption"
				if ($errorMessages.Count -gt 0) {
					exit 1
				}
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
