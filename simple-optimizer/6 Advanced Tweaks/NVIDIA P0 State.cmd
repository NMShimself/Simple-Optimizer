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

$Host.UI.RawUI.WindowTitle = "NVIDIA P0 State Configuration (Administrator)"
$Host.UI.RawUI.BackgroundColor = "Black"
$Host.PrivateData.ProgressBackgroundColor = "Black"
$Host.PrivateData.ProgressForegroundColor = "White"

function Set-P0State([switch]$Default) {
	$basePath = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
	$adapters = @(Get-ChildItem -LiteralPath $basePath -Force -ErrorAction SilentlyContinue -ErrorVariable readErrors |
		Where-Object { $_.PSChildName -match '^\d{4}$' })

	if (-not $Default) {
		$adapters = @($adapters | Where-Object { $_.GetValue('MatchingDeviceId') -match 'VEN_10DE' })
	}

	$failures = 0
	# "Properties" keys are always reserved for SYSTEM, so being denied there is normal.
	foreach ($readError in ($readErrors | Where-Object { "$($_.TargetObject)" -notlike '*\Properties' })) {
		$failures++
		Write-Host "[FAILED] $($readError.TargetObject): $($readError.Exception.Message)" -ForegroundColor Red
	}
	if ($adapters.Count -eq 0) {
		Write-Host 'No NVIDIA graphics card was found.' -ForegroundColor Red
		return 1
	}

	foreach ($adapter in $adapters) {
		$label = "$($adapter.GetValue('DriverDesc')) ($($adapter.PSChildName))"
		try {
			if ($Default) {
				if ($adapter.GetValueNames() -contains 'DisableDynamicPstate') {
					Remove-ItemProperty -LiteralPath $adapter.PSPath -Name 'DisableDynamicPstate' -Force -ErrorAction Stop
				}
				Write-Host "[OK] $label - DisableDynamicPstate: not set" -ForegroundColor Green
				continue
			}
			New-ItemProperty -LiteralPath $adapter.PSPath -Name 'DisableDynamicPstate' -PropertyType DWord -Value 1 -Force -ErrorAction Stop | Out-Null
			if ((Get-ItemProperty -LiteralPath $adapter.PSPath -Name 'DisableDynamicPstate' -ErrorAction Stop).DisableDynamicPstate -ne 1) {
				throw 'Windows did not report the expected value.'
			}
			Write-Host "[OK] $label - DisableDynamicPstate: 1" -ForegroundColor Green
		}
		catch {
			$failures++
			Write-Host "[FAILED] ${label}: $($_.Exception.Message)" -ForegroundColor Red
		}
	}
	return [int]($failures -gt 0)
}

while ($true) {
	Clear-Host
	Write-Host "=========================="
	Write-Host "NVIDIA P0 State"
	Write-Host "=========================="
	Write-Host "Always Force Max Boost Clock`n"
	Write-Host "1. On (Recommended)"
	Write-Host "2. Default (Off)"
	Write-Host "0. Exit"
	Write-Host ""
	Write-Host "Select option: " -NoNewline

	$choice = ''
	while ($true) {
		$keyInfo = [Console]::ReadKey($true)
		$choice = $keyInfo.KeyChar.ToString()
		if ($choice -match '^[0-2]$') {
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
			Write-Host "P0 State: On...`n" -ForegroundColor Cyan
			$exitCode = Set-P0State

			Write-Host "`nPress any key to exit..." -ForegroundColor Gray
			$null = [Console]::ReadKey($true)
			exit $exitCode
		}
		'2' {
			Clear-Host
			Write-Host "P0 State: Default...`n" -ForegroundColor Cyan
			$exitCode = Set-P0State -Default

			Write-Host "`nPress any key to exit..." -ForegroundColor Gray
			$null = [Console]::ReadKey($true)
			exit $exitCode
		}
	}
}
