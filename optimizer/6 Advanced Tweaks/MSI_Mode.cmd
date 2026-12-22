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

$Host.UI.RawUI.WindowTitle = "MSI Mode Configuration (Administrator)"
$Host.UI.RawUI.BackgroundColor = "Black"
$Host.PrivateData.ProgressBackgroundColor = "Black"
$Host.PrivateData.ProgressForegroundColor = "White"

$infText = @{}

function Get-InfSection([string]$Inf, [string]$Section) {
	if (-not $infText.ContainsKey($Inf)) {
		$infText[$Inf] = Get-Content -LiteralPath "$env:SystemRoot\INF\$Inf" -Raw -ErrorAction Stop
	}
	$pattern = '(?ims)^[ \t]*\[' + [regex]::Escape($Section) + '\](.*?)(?=^[ \t]*\[|\z)'
	foreach ($match in [regex]::Matches($infText[$Inf], $pattern)) {
		$match.Groups[1].Value -split '\r?\n' | ForEach-Object { ($_ -replace ';.*$').Trim() } | Where-Object { $_ }
	}
}

# The defaults differ per device, so they are read from the INF file of the installed driver.
function Get-DriverDefaults([string]$InstanceId) {
	$defaults = @{}
	$driver = (Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Enum\$InstanceId" -ErrorAction Stop).Driver
	if (-not $driver) {
		return $defaults
	}
	$install = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$driver" -ErrorAction Stop
	if (-not $install.InfPath) {
		return $defaults
	}

	$infs = @($install.InfPath)
	$sections = @("$($install.InfSection)$($install.InfSectionExt).HW")
	for ($i = 0; $i -lt $sections.Count; $i++) {
		foreach ($line in @($infs | ForEach-Object { Get-InfSection $_ $sections[$i] })) {
			if ($line -match '^Include\s*=\s*(.+)$') {
				$infs += @($Matches[1] -split '\s*,\s*' | Where-Object { $_ -and $infs -notcontains $_ })
			}
			elseif ($line -match '^(?:AddReg|Needs)\s*=\s*(.+)$') {
				$sections += @($Matches[1] -split '\s*,\s*' | Where-Object { $_ -and $sections -notcontains $_ })
			}
			elseif ($line -match '^HKR\s*,\s*"?([^",]*)"?\s*,\s*"?(MSISupported)"?\s*,\s*([^,]*),\s*"?([^"]+)"?$') {
				$defaults["$($Matches[1])\$($Matches[2])"] = [int]$Matches[4]
			}
		}
	}
	return $defaults
}

function Set-MsiMode([switch]$Default) {
	try {
		$gpuDevices = @(Get-PnpDevice -Class Display -ErrorAction Stop)
	}
	catch {
		Write-Host "Could not find any display devices: $($_.Exception.Message)" -ForegroundColor Red
		return 1
	}

	$failures = 0
	$msiKey = 'Interrupt Management\MessageSignaledInterruptProperties'
	foreach ($gpu in $gpuDevices) {
		$label = "$($gpu.FriendlyName) ($($gpu.InstanceId))"
		$regPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($gpu.InstanceId)\Device Parameters\$msiKey"
		try {
			$value = if ($Default) { (Get-DriverDefaults $gpu.InstanceId)["$msiKey\MSISupported"] } else { 1 }
			if ($null -eq $value) {
				if ((Test-Path -LiteralPath $regPath) -and (Get-Item -LiteralPath $regPath -ErrorAction Stop).GetValueNames() -contains 'MSISupported') {
					Remove-ItemProperty -LiteralPath $regPath -Name 'MSISupported' -Force -ErrorAction Stop
				}
				Write-Host "[OK] $label - MSISupported: not set" -ForegroundColor Green
				continue
			}
			if (-not (Test-Path -LiteralPath $regPath)) {
				New-Item -Path $regPath -Force -ErrorAction Stop | Out-Null
			}
			New-ItemProperty -LiteralPath $regPath -Name 'MSISupported' -PropertyType DWord -Value $value -Force -ErrorAction Stop | Out-Null
			if ((Get-ItemProperty -LiteralPath $regPath -Name 'MSISupported' -ErrorAction Stop).MSISupported -ne $value) {
				throw 'Windows did not report the expected value.'
			}
			Write-Host "[OK] $label - MSISupported: $value" -ForegroundColor Green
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
	Write-Host "MSI Mode Configuration"
	Write-Host "=========================="
	Write-Host ""
	Write-Host "1. Msi Mode: On (Recommended)"
	Write-Host "2. Msi Mode: Default"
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
			Write-Host "Msi Mode: On...`n" -ForegroundColor Cyan
			$exitCode = Set-MsiMode

			Write-Host "`nPress any key to exit..." -ForegroundColor Gray
			$null = [Console]::ReadKey($true)
			exit $exitCode
		}
		'2' {
			Clear-Host
			Write-Host "Msi Mode: Default...`n" -ForegroundColor Cyan
			$exitCode = Set-MsiMode -Default

			Write-Host "`nPress any key to exit..." -ForegroundColor Gray
			$null = [Console]::ReadKey($true)
			exit $exitCode
		}
	}
}
