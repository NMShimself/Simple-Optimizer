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

$Host.UI.RawUI.WindowTitle = "Memory Compression Settings (Administrator)"
$Host.UI.RawUI.BackgroundColor = "Black"
$Host.PrivateData.ProgressBackgroundColor = "Black"
$Host.PrivateData.ProgressForegroundColor = "White"

function Set-MemoryCompression([bool]$Enabled) {
	$state = if ($Enabled) { 'enabled' } else { 'disabled' }
	try {
		if ($Enabled) {
			Enable-MMAgent -MemoryCompression -ErrorAction Stop | Out-Null
		}
		else {
			Disable-MMAgent -MemoryCompression -ErrorAction Stop | Out-Null
		}
		if ((Get-MMAgent -ErrorAction Stop).MemoryCompression -ne $Enabled) {
			throw 'Windows still reports the old setting. Restart your PC and use "Check Status".'
		}
		Write-Host "Memory Compression is now $state!" -ForegroundColor Green
		return 0
	}
	catch {
		Write-Host "Memory Compression could not be $($state): $($_.Exception.Message)" -ForegroundColor Red
		return 1
	}
}

while ($true) {
	Clear-Host
	Write-Host "=========================="
	Write-Host "Memory Compression"
	Write-Host "=========================="
	Write-Host ""
	Write-Host "1. Memory Compression: Off (Recommended)"
	Write-Host "2. Memory Compression: Default (On)"
	Write-Host "3. Check Status"
	Write-Host "0. Exit"
	Write-Host ""
	Write-Host "Select option: " -NoNewline

	$choice = ''
	while ($true) {
		$keyInfo = [Console]::ReadKey($true)
		$choice = $keyInfo.KeyChar.ToString()
		if ($choice -match '^[0-3]$') {
			Write-Host $choice
			break
		}
	}

	switch ($choice) {
		'0' {
			exit
		}
		'1' {
			Clear-Host
			Write-Host "Disabling Memory Compression..." -ForegroundColor Cyan
			$exitCode = Set-MemoryCompression $false
			Pause
			exit $exitCode
		}
		'2' {
			Clear-Host
			Write-Host "Enabling Memory Compression..." -ForegroundColor Cyan
			$exitCode = Set-MemoryCompression $true
			Pause
			exit $exitCode
		}
		'3' {
			Clear-Host
			Write-Host "SETTINGS MAY TAKE A WHILE TO INITIALIZE AFTER REBOOT" -ForegroundColor Yellow
			Write-Host "WAIT A SHORT PERIOD BEFORE CHECKING`n" -ForegroundColor Yellow

			# show mmagent
			Get-MMAgent

			Write-Host "`nPress any key to return to the menu..." -ForegroundColor Gray
			$null = [Console]::ReadKey($true)
		}
	}
}
