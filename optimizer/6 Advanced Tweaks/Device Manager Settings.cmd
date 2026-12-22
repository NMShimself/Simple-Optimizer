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

$Host.UI.RawUI.WindowTitle = "Device Manager Power Savings (Administrator)"
$Host.UI.RawUI.BackgroundColor = "Black"
$Host.PrivateData.ProgressBackgroundColor = "Black"
$Host.PrivateData.ProgressForegroundColor = "White"

$deviceTypes = @("ACPI", "HID", "PCI", "USB")
$failures = [ordered]@{}
$script:processed = 0

function Get-DeviceRegistryKeys {
	param(
		[string]$DeviceType,
		[string]$ChildName
	)

	$path = "HKLM:\SYSTEM\CurrentControlSet\Enum\$DeviceType"
	if (-not (Test-Path -Path $path)) {
		return @()
	}
	Get-ChildItem -Path $path -Recurse -ErrorAction SilentlyContinue -ErrorVariable readErrors |
	Where-Object { $_.PSChildName -eq $ChildName }

	# "Properties" keys are always reserved for SYSTEM, so being denied there is normal.
	foreach ($readError in ($readErrors | Where-Object { "$($_.TargetObject)" -notlike '*\Properties' })) {
		$failures["$($readError.TargetObject)"] = $readError.Exception.Message
	}
}

function Set-RegistryValue {
	param(
		$Key,
		[string]$Name,
		[string]$Type,
		$Value
	)
	try {
		New-ItemProperty -LiteralPath $Key.PSPath -Name $Name -PropertyType $Type -Value $Value -Force -ErrorAction Stop | Out-Null
		$actual = (Get-ItemProperty -LiteralPath $Key.PSPath -Name $Name -ErrorAction Stop).$Name
		if ("$actual" -ne "$Value") {
			throw 'Windows did not report the expected value.'
		}
		$script:processed++
	}
	catch {
		$failures["$($Key.Name) :: $Name"] = $_.Exception.Message
	}
}

function Remove-RegistryValue {
	param(
		$Key,
		[string]$Name
	)
	try {
		if ($Key.GetValueNames() -contains $Name) {
			Remove-ItemProperty -LiteralPath $Key.PSPath -Name $Name -Force -ErrorAction Stop
		}
		$script:processed++
	}
	catch {
		$failures["$($Key.Name) :: $Name"] = $_.Exception.Message
	}
}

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
			elseif ($line -match '^HKR\s*,\s*"?([^",]*)"?\s*,\s*"?(EnhancedPowerManagementEnabled|SelectiveSuspendEnabled|SelectiveSuspendOn|WaitWakeEnabled|IdleInWorkingState)"?\s*,\s*([^,]*),\s*"?([^"]+)"?$') {
				$entry = $Matches
				$defaults["$($entry[1])\$($entry[2])"] = @{
					Type  = if ($entry[3] -match 'DWORD|0x0*1000[13]') { 'DWord' } else { 'Binary' }
					Value = [int]$entry[4]
				}
			}
		}
	}
	return $defaults
}

function Restore-RegistryValues($Key, [string]$SubKey, [string[]]$Names) {
	try {
		$defaults = Get-DriverDefaults ($Key.Name -replace '^.*?\\Enum\\(.+)\\Device Parameters.*$', '$1')
	}
	catch {
		$failures[$Key.Name] = $_.Exception.Message
		return
	}
	foreach ($name in $Names) {
		$default = $defaults["$SubKey\$name"]
		if ($null -eq $default) {
			Remove-RegistryValue -Key $Key -Name $name
		}
		elseif ($default.Type -eq 'Binary') {
			Set-RegistryValue -Key $Key -Name $name -Type Binary -Value ([byte[]]@($default.Value))
		}
		else {
			Set-RegistryValue -Key $Key -Name $name -Type DWord -Value $default.Value
		}
	}
}

function Show-Result([string]$SuccessMessage) {
	if ($failures.Count -eq 0 -and $script:processed -gt 0) {
		Write-Host "`n$SuccessMessage" -ForegroundColor Green
		return 0
	}
	if ($failures.Count -eq 0) {
		Write-Host "`nNo device settings were found." -ForegroundColor Red
		return 1
	}
	Write-Host ''
	foreach ($label in $failures.Keys) {
		Write-Host "[FAILED] ${label}: $($failures[$label])" -ForegroundColor Red
	}
	Write-Host "`n$($failures.Count) error(s), $($script:processed) setting(s) OK." -ForegroundColor Red
	return 1
}

function Disable-DevicePowerSavings {
	# Registry-based approach
	foreach ($dev in $deviceTypes) {
		Write-Host "  Processing $dev..." -ForegroundColor DarkCyan
		$paramKeys = Get-DeviceRegistryKeys -DeviceType $dev -ChildName "Device Parameters"
		foreach ($key in $paramKeys) {
			Set-RegistryValue -Key $key -Name "EnhancedPowerManagementEnabled" -Type DWord -Value 0
			Set-RegistryValue -Key $key -Name "SelectiveSuspendEnabled" -Type Binary -Value ([byte[]]@(0x00))
			Set-RegistryValue -Key $key -Name "SelectiveSuspendOn" -Type DWord -Value 0
			Set-RegistryValue -Key $key -Name "WaitWakeEnabled" -Type DWord -Value 0
		}

		$wdfKeys = Get-DeviceRegistryKeys -DeviceType $dev -ChildName "WDF"
		foreach ($key in $wdfKeys) {
			Set-RegistryValue -Key $key -Name "IdleInWorkingState" -Type DWord -Value 0
		}
	}


}

function Restore-DevicePowerSavingsDefault {
	# Registry-based approach
	foreach ($dev in $deviceTypes) {
		Write-Host "  Processing $dev..." -ForegroundColor DarkCyan
		$paramKeys = Get-DeviceRegistryKeys -DeviceType $dev -ChildName "Device Parameters"
		foreach ($key in $paramKeys) {
			Restore-RegistryValues -Key $key -SubKey "" -Names "EnhancedPowerManagementEnabled", "SelectiveSuspendEnabled", "SelectiveSuspendOn", "WaitWakeEnabled"
		}

		$wdfKeys = Get-DeviceRegistryKeys -DeviceType $dev -ChildName "WDF"
		foreach ($key in $wdfKeys) {
			Restore-RegistryValues -Key $key -SubKey "WDF" -Names "IdleInWorkingState"
		}
	}


}

while ($true) {
	Clear-Host
	Write-Host "========================================="
	Write-Host "Device Manager Power Savings & Wake"
	Write-Host "========================================="
	Write-Host ""
	Write-Host "1. Power Savings & Wake: Off (Recommended)"
	Write-Host "2. Power Savings & Wake: Default (On)"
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
			Write-Host "Applying Power Savings: Off...`n" -ForegroundColor Cyan
			Disable-DevicePowerSavings
			$exitCode = Show-Result "Power Savings is now turned OFF!"
			Write-Host "`nPress any key to exit..." -ForegroundColor Gray
			$null = [Console]::ReadKey($true)
			exit $exitCode
		}
		'2' {
			Clear-Host
			Write-Host "Applying Power Savings: Default...`n" -ForegroundColor Cyan
			Restore-DevicePowerSavingsDefault
			$exitCode = Show-Result "Power Savings is now turned back on (Default)!"
			Write-Host "`nPress any key to exit..." -ForegroundColor Gray
			$null = [Console]::ReadKey($true)
			exit $exitCode
		}
	}
}
