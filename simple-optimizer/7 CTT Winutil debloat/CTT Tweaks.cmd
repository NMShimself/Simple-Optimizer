<# :
@echo off
setlocal DisableDelayedExpansion
set "SIMPLE_OPTIMIZER_ENTRY=%~f0"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "$entry = $env:SIMPLE_OPTIMIZER_ENTRY; try { $identity = [Security.Principal.WindowsIdentity]::GetCurrent(); if (([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { & ([scriptblock]::Create([IO.File]::ReadAllText($entry))) } else { $child = Start-Process -FilePath $entry -Verb RunAs -Wait -PassThru -ErrorAction Stop; exit $child.ExitCode } } catch { Write-Error $_.Exception.Message; exit 1 }"
exit /b %errorlevel%

.NOTES
    Author         : NMShimself a.k.a NMS @NMShimself
    GitHub         : https://github.com/NMShimself

    The CTT tweaks are taken from WinUtil (https://github.com/ChrisTitusTech/winutil):

	Author         : Chris Titus @christitustech
    Runspace Author: @DeveloperDurp
    GitHub         : https://github.com/ChrisTitusTech
    Version        : 26.12.13

    MIT License

    Copyright (c) 2022 CT Tech Group LLC

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
#>

$ErrorActionPreference = 'Stop'

function Read-Choice([string[]]$Keys) {
	do {
		$key = [string][Console]::ReadKey($true).KeyChar
	} until ($key -in $Keys)
	Write-Host $key
	return $key
}

function Confirm-TweakGroup([string]$Label) {
	Write-Host "${Label}? (Y/N): " -NoNewline
	do {
		$answer = [Console]::ReadKey($true).KeyChar
	} until ($answer -in 'Y', 'N')
	Write-Host $answer
	return $answer -eq 'Y'
}

function Invoke-Tool([string]$Command, [string[]]$Arguments) {
	if (-not (Get-Command $Command -ErrorAction SilentlyContinue)) {
		throw "$Command was not found."
	}
	$ErrorActionPreference = 'Continue'
	$output = & $Command @Arguments 2>&1 | ForEach-Object { "$_".Trim() } | Where-Object { $_ } | Select-Object -Last 3
	if ($LASTEXITCODE -ne 0) {
		throw "$Command $($Arguments -join ' ') failed (exit code $LASTEXITCODE). $($output -join ' ')"
	}
}

function Get-CurrentUserSid {
	[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
}

function Restart-Explorer {
	Get-Process -Name explorer -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
	Start-Sleep -Seconds 2
	if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
		Start-Process explorer.exe
	}
}

function Get-ServiceStartup([string]$Name) {
	$path = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
	if (-not (Test-Path -LiteralPath $path)) {
		return
	}
	$key = Get-Item -LiteralPath $path
	switch ($key.GetValue('Start')) {
		2 { if ($key.GetValue('DelayedAutostart') -eq 1) { 'delayed-auto' } else { 'auto' } }
		3 { 'demand' }
		4 { 'disabled' }
	}
}

function Set-ServiceStartup([string]$Name, [string]$Startup) {
	Invoke-Tool sc.exe @('config', $Name, 'start=', $Startup)
	if ((Get-ServiceStartup $Name) -ne $Startup) {
		throw "$Name did not change to '$Startup'."
	}
}

function New-CttValue([string]$Path, [string]$Name, [string]$Type, $Value, $Default) {
	[pscustomobject]@{ Path = $Path; Name = $Name; Type = $Type; Value = $Value; Default = $Default }
}

function New-CttService([string]$Name, [string]$Startup, [string]$Expected, [string]$Default) {
	[pscustomobject]@{ Name = $Name; Startup = $Startup; Expected = $Expected; Default = $Default }
}

function Get-CttValue($Entry) {
	if (Test-Path -LiteralPath $Entry.Path) {
		(Get-Item -LiteralPath $Entry.Path).GetValue($Entry.Name)
	}
}

function Set-CttValue($Entry, [switch]$Default) {
	$target = if ($Default) { $Entry.Default } else { $Entry.Value }
	if ($null -eq $target) {
		if ($null -ne (Get-CttValue $Entry)) {
			Remove-ItemProperty -LiteralPath $Entry.Path -Name $Entry.Name -Force
		}
	}
	else {
		if (-not (Test-Path -LiteralPath $Entry.Path)) {
			New-Item -Path $Entry.Path -Force | Out-Null
		}
		New-ItemProperty -LiteralPath $Entry.Path -Name $Entry.Name -PropertyType $Entry.Type -Value $target -Force | Out-Null
	}
	if ("$(Get-CttValue $Entry)" -ne "$target") {
		throw 'Windows did not report the expected value.'
	}
}

function Set-CttService($Entry, [switch]$Default) {
	$current = Get-ServiceStartup $Entry.Name
	$target = if ($Default) { $Entry.Default } else { $Entry.Startup }
	if (-not $current) {
		Write-Host "  [SKIPPED] $($Entry.Name): not installed." -ForegroundColor DarkGray
		return
	}
	if ($current -eq $target) {
		return
	}
	# As in WinUtil, a service with another startup type was changed on purpose.
	$types = @{ 'auto' = 'Automatic'; 'delayed-auto' = 'Automatic'; 'demand' = 'Manual'; 'disabled' = 'Disabled' }
	if (-not $Default -and $types[$current] -ne $Entry.Expected) {
		Write-Host "  [SKIPPED] $($Entry.Name): is set to $($types[$current])." -ForegroundColor DarkGray
		return
	}
	Set-ServiceStartup $Entry.Name $target
}

function New-CttRestorePoint {
	Enable-ComputerRestore -Drive "$env:SystemDrive\"
	$before = @(Get-ComputerRestorePoint).SequenceNumber | Sort-Object | Select-Object -Last 1
	Checkpoint-Computer -Description 'Simple Optimizer' -RestorePointType MODIFY_SETTINGS
	$after = @(Get-ComputerRestorePoint).SequenceNumber | Sort-Object | Select-Object -Last 1
	if ($null -eq $after -or $after -eq $before) {
		throw 'Windows did not create a restore point.'
	}
}

function Remove-CttApp([string[]]$Names) {
	$errors = @()
	foreach ($name in $Names) {
		try {
			Get-AppxPackage -Name $name -AllUsers | Remove-AppxPackage -AllUsers
			if (Get-AppxPackage -Name $name) {
				throw "$name is still installed."
			}
		}
		catch {
			$errors += $_.Exception.Message
		}
	}
	if ($errors) {
		throw ($errors -join ' ')
	}
}

function Install-CttApp([string]$Id, [string]$Source) {
	Invoke-Tool winget.exe @('install', '--id', $Id, '--exact', '--source', $Source, '--silent',
		'--accept-source-agreements', '--accept-package-agreements', '--disable-interactivity')
}

function Test-EdgeInstalled {
	Test-Path -LiteralPath "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
}

function Remove-Edge {
	$setup = Get-ChildItem -Path "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\*\Installer\setup.exe" -ErrorAction SilentlyContinue |
		Select-Object -Last 1
	if (-not $setup) {
		throw 'The Edge uninstaller was not found.'
	}
	# Windows only unlocks the uninstaller when this legacy file exists.
	New-Item -Path "$env:SystemRoot\SystemApps\Microsoft.MicrosoftEdge_8wekyb3d8bbwe\MicrosoftEdge.exe" -ItemType File -Force | Out-Null
	Start-Process -FilePath $setup.FullName -ArgumentList '--uninstall --system-level --force-uninstall --delete-profile' -Wait
	if (Test-EdgeInstalled) {
		throw 'Microsoft Edge is still installed.'
	}
}

function Test-OneDriveInstalled {
	(Test-Path -LiteralPath "$env:LocalAppData\Microsoft\OneDrive\OneDrive.exe") -or
		(Test-Path -LiteralPath "$env:ProgramFiles\Microsoft OneDrive\OneDrive.exe")
}

function Remove-OneDrive {
	$folder = $env:OneDrive
	$hasFolder = $folder -and (Test-Path -LiteralPath $folder -PathType Container)
	if ($hasFolder) {
		$acl = Get-Acl -LiteralPath $folder
	}
	try {
		if ($hasFolder) {
			# Protects the user's files while the uninstaller runs.
			Invoke-Tool icacls.exe @($folder, '/deny', '*S-1-5-32-544:(D,DC)')
		}
		Start-Process -FilePath "$env:SystemRoot\System32\OneDriveSetup.exe" -ArgumentList '/uninstall' -Wait
		if (Test-OneDriveInstalled) {
			throw 'OneDrive is still installed.'
		}
		Get-Process -Name FileCoAuth, explorer -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
		foreach ($leftover in "$env:LocalAppData\Microsoft\OneDrive", "$env:ProgramData\Microsoft OneDrive") {
			if (Test-Path -LiteralPath $leftover) {
				Remove-Item -LiteralPath $leftover -Recurse -Force
			}
		}
	}
	finally {
		if ($hasFolder) {
			Set-Acl -LiteralPath $folder -AclObject $acl
		}
	}
	if ($hasFolder -and -not (Get-ChildItem -LiteralPath $folder -Force)) {
		[IO.Directory]::Delete($folder, $false)
		[Environment]::SetEnvironmentVariable('OneDrive', $null, 'User')
	}
	if (Get-ServiceStartup OneSyncSvc) {
		Set-ServiceStartup OneSyncSvc disabled
	}
}

function Get-EndOfLifePath {
	"HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore\EndOfLife\$(Get-CurrentUserSid)"
}

function Disable-WindowsAI {
	$coreAI = (Get-AppxPackage -Name MicrosoftWindows.Client.CoreAI | Select-Object -First 1).PackageFullName
	if ($coreAI) {
		# Marks the system app as removable for this user.
		New-Item -Path "$(Get-EndOfLifePath)\$coreAI" -Force | Out-Null
		Remove-AppxPackage -Package $coreAI
	}
	Remove-CttApp '*Copilot*', 'Microsoft.MicrosoftOfficeHub'
	try {
		Invoke-Tool winget.exe @('uninstall', '--exact', '--name', 'Copilot', '--silent', '--force', '--accept-source-agreements', '--disable-interactivity')
	}
	catch {
		# winget also reports an error when there is no other Copilot app left to remove.
		$null = $_
	}
	if (Get-ServiceStartup WSAIFabricSvc) {
		Set-ServiceStartup WSAIFabricSvc disabled
	}
	$recall = Get-WindowsOptionalFeature -Online | Where-Object FeatureName -EQ 'Recall'
	if ($recall -and "$($recall.State)" -notlike 'Disable*') {
		Disable-WindowsOptionalFeature -Online -FeatureName Recall -NoRestart -WarningAction SilentlyContinue | Out-Null
	}
}

function Restore-WindowsAI {
	Get-ChildItem -LiteralPath (Get-EndOfLifePath) -ErrorAction SilentlyContinue |
		Where-Object PSChildName -Like 'MicrosoftWindows.Client.CoreAI_*' |
		ForEach-Object { Remove-Item -LiteralPath $_.PSPath -Recurse -Force }
	if (Get-ServiceStartup WSAIFabricSvc) {
		Set-ServiceStartup WSAIFabricSvc auto
	}
	$recall = Get-WindowsOptionalFeature -Online | Where-Object FeatureName -EQ 'Recall'
	if ($recall -and "$($recall.State)" -like 'Disable*') {
		Enable-WindowsOptionalFeature -Online -FeatureName Recall -NoRestart -WarningAction SilentlyContinue | Out-Null
	}
	if (-not (Get-AppxPackage -Name Microsoft.Copilot)) {
		Install-CttApp 9NHT9RB2F4HD msstore
	}
	if (-not (Get-AppxPackage -Name Microsoft.MicrosoftOfficeHub)) {
		Install-CttApp 9WZDNCRD29V9 msstore
	}
	Write-Host '  The Windows AI system package (CoreAI) cannot be restored.' -ForegroundColor Yellow
}

function Set-DefenderSampleSubmission([int]$Consent) {
	try {
		Set-MpPreference -SubmitSamplesConsent $Consent
	}
	catch {
		# 0x800106ba: Defender is not running, for example because another antivirus is installed.
		if ($_.Exception.Message -notmatch '0x800106ba') {
			throw
		}
		Write-Host '  Microsoft Defender is not running, sample submission skipped.' -ForegroundColor DarkGray
	}
}

function Clear-Folder([string]$Path) {
	foreach ($item in Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue) {
		Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction SilentlyContinue
	}
}

function Disable-SystemDriveBitLocker {
	$volume = Get-BitLockerVolume -MountPoint $env:SystemDrive
	if ("$($volume.VolumeStatus)" -in 'FullyDecrypted', 'DecryptionInProgress') {
		return
	}
	Disable-BitLocker -MountPoint $env:SystemDrive | Out-Null
	$status = "$((Get-BitLockerVolume -MountPoint $env:SystemDrive).VolumeStatus)"
	if ($status -notin 'FullyDecrypted', 'DecryptionInProgress') {
		throw "$env:SystemDrive is still encrypted ($status)."
	}
	Write-Host "  $env:SystemDrive is being decrypted in the background." -ForegroundColor DarkGray
}

function Block-RazerInstaller {
	$folder = "$env:SystemRoot\Installer\Razer"
	if (Test-Path -LiteralPath $folder) {
		Get-ChildItem -LiteralPath $folder -Force | Remove-Item -Recurse -Force
	}
	else {
		New-Item -Path $folder -ItemType Directory | Out-Null
	}
	Invoke-Tool icacls.exe @($folder, '/deny', '*S-1-1-0:(W)')
}

function Unblock-RazerInstaller {
	$folder = "$env:SystemRoot\Installer\Razer"
	if (Test-Path -LiteralPath $folder) {
		Invoke-Tool icacls.exe @($folder, '/remove:d', '*S-1-1-0')
	}
}

function Restore-Widgets {
	foreach ($app in @(
			@('Microsoft.WidgetsPlatformRuntime', '9N3RK8ZV2ZR8'),
			@('MicrosoftWindows.Client.WebExperience', '9MSSGKG348SP')
		)) {
		if (-not (Get-AppxPackage -Name $app[0])) {
			Install-CttApp $app[1] msstore
		}
	}
}

function Invoke-DiskCleanup {
	Write-Host '  Cleaning up Windows components, this can take several minutes...' -ForegroundColor DarkGray
	Start-Process cleanmgr.exe -ArgumentList '/d C: /VERYLOWDISK'
	Dism.exe /online /Cleanup-Image /StartComponentCleanup /ResetBase | Out-Host
	if ($LASTEXITCODE -notin 0, 3010) {
		$code = $LASTEXITCODE
		$hint = if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { ' Restart Windows and run it again.' }
		throw "Dism.exe failed (exit code $code).$hint"
	}
}

function Set-WinUtilClassicContextMenu {
	param([switch]$Undo)

	$clsidPath = 'HKCU:\Software\Classes\CLSID'
	$legacyPath = "$clsidPath\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}"
	$workaroundPath = "$clsidPath\{51668040-5e31-4023-bbe3-149163bd80f1}"
	$serverPath = "$workaroundPath\InprocServer32"
	$markerName = 'WinUtilClassicContextMenu'

	$workaroundKey = $null
	try {
		$workaroundKey = Get-Item -LiteralPath $workaroundPath -ErrorAction Stop
	} catch [System.Management.Automation.ItemNotFoundException] {
	}
	$marker = if ($null -ne $workaroundKey) { $workaroundKey.GetValue($markerName) }
	$ownsWorkaround = $marker -is [int] -and $marker -eq 1

	if ($Undo) {
		try {
			Remove-Item -LiteralPath $legacyPath -Recurse -Force -ErrorAction Stop
		} catch [System.Management.Automation.ItemNotFoundException] {
		}

		if ($ownsWorkaround) {
			try {
				if ($workaroundKey.ValueCount -gt 1 -or
					($workaroundKey.GetSubKeyNames() | Where-Object { $_ -ne 'InprocServer32' })) {
					throw "The classic context menu registry key '$workaroundPath' has additional entries and was left intact."
				}
				if ($workaroundKey.SubKeyCount -gt 0) {
					$serverKey = Get-Item -LiteralPath $serverPath -ErrorAction Stop
					if ($serverKey.SubKeyCount -gt 0 -or $serverKey.ValueCount -gt 1 -or
						($serverKey.ValueCount -eq 1 -and
							($serverKey.GetValueNames() -notcontains '' -or
							 $serverKey.GetValueKind('') -ne [Microsoft.Win32.RegistryValueKind]::String -or
							 $serverKey.GetValue('') -ne ''))) {
						throw "The classic context menu registry key '$serverPath' has been changed and was left intact."
					}
				}
				Remove-Item -LiteralPath $workaroundPath -Recurse -Force -ErrorAction Stop
			} catch [System.Management.Automation.ItemNotFoundException] {
			}
		}
	} else {
		New-Item -Path $legacyPath -Name InprocServer32 -Value '' -Force -ErrorAction Stop | Out-Null

		if ($null -eq $workaroundKey) {
			$workaroundKey = New-Item -Path $workaroundPath -ErrorAction Stop
			try {
				New-ItemProperty -LiteralPath $workaroundPath -Name $markerName -Value 1 -PropertyType DWord -ErrorAction Stop | Out-Null
			} catch {
				if ($workaroundKey.ValueCount -eq 0 -and $workaroundKey.SubKeyCount -eq 0) {
					Remove-Item -LiteralPath $workaroundPath -ErrorAction Stop
				}
				throw
			}
			$ownsWorkaround = $true
		}
		if ($ownsWorkaround -and -not (Test-Path -LiteralPath $serverPath -ErrorAction Stop)) {
			New-Item -Path $serverPath -Value '' -ErrorAction Stop | Out-Null
		} elseif ($ownsWorkaround) {
			$serverKey = Get-Item -LiteralPath $serverPath -ErrorAction Stop
			if ($serverKey.ValueCount -eq 0 -and $serverKey.SubKeyCount -eq 0) {
				Set-Item -LiteralPath $serverPath -Value '' -Force -ErrorAction Stop
			}
		}
	}
}

function Set-WinUtilStoreSearch {
	param([switch]$Undo)

	$storeData = "$env:LocalAppData\Packages\Microsoft.WindowsStore_8wekyb3d8bbwe\LocalState"
	if (-not (Test-Path -LiteralPath $storeData)) { return }

	$statePath = 'HKCU:\Software\WinUtil\StoreSearch'
	$stateKey = if (Test-Path -LiteralPath $statePath) { Get-Item -LiteralPath $statePath -ErrorAction Stop }
	$accessSection = [System.Security.AccessControl.AccessControlSections]::Access
	$everyone = [System.Security.Principal.SecurityIdentifier]::new('S-1-1-0')

	$updateTarget = {
		param($name)
		if ($name -ne '.' -and ($name -notlike 'store*.db' -or $name -match '[/\\:]')) {
			throw "Invalid Store search ACL state name '$name'."
		}
		$path = if ($name -eq '.') { $storeData } else { Join-Path $storeData $name }
		$saved = if ($null -ne $stateKey) { $stateKey.GetValue($name) }
		$state = if ($saved) { $saved | ConvertFrom-Json -ErrorAction Stop }
		if (-not (Test-Path -LiteralPath $path)) {
			if ($Undo) { Remove-ItemProperty -LiteralPath $statePath -Name $name -ErrorAction Stop }
			return
		}
		$created = (Get-Item -LiteralPath $path -ErrorAction Stop).CreationTimeUtc.Ticks
		$acl = Get-Acl -LiteralPath $path -ErrorAction Stop
		$current = $acl.GetSecurityDescriptorSddlForm($accessSection)

		if ($state) {
			if ($created -ne $state.Created) {
				if ($Undo) {
					Remove-ItemProperty -LiteralPath $statePath -Name $name -ErrorAction Stop
					return
				}
				throw "Store search target '$path' was replaced; undo its saved state before applying again."
			}
			$comparableCurrent = $current -replace '^D:(P?)AI', 'D:$1'
			$comparableOriginal = $state.Original -replace '^D:(P?)AI', 'D:$1'
			$comparableApplied = $state.Applied -replace '^D:(P?)AI', 'D:$1'
			if ($comparableCurrent -ne $comparableOriginal -and $comparableCurrent -ne $comparableApplied) {
				throw "Permissions on '$path' changed after the Store search tweak; leaving them intact."
			}
			$desired = if ($Undo) { $state.Original } else { $state.Applied }
			if ($current -ne $desired) {
				$acl.SetSecurityDescriptorSddlForm($desired, $accessSection)
				Set-WinUtilStoreSearchAcl -Path $path -AclObject $acl
			}
			if ($Undo) { Remove-ItemProperty -LiteralPath $statePath -Name $name -ErrorAction Stop }
			return
		}

		if ($Undo) { return }
		$rights = if ($name -eq '.') { [System.Security.AccessControl.FileSystemRights]::WriteData } else { [System.Security.AccessControl.FileSystemRights]::FullControl }
		$rules = $acl.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier])
		if ($rules | Where-Object {
			$_.AccessControlType -eq 'Deny' -and $_.IdentityReference -eq $everyone -and
			$_.PropagationFlags -notmatch 'InheritOnly' -and ($_.FileSystemRights -band $rights) -eq $rights
		}) { return }

		$acl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new($everyone, $rights, 'Deny'))
		$state = [ordered]@{ Created = $created; Original = $current; Applied = $acl.GetSecurityDescriptorSddlForm($accessSection) }
		if ($null -eq $stateKey) {
			$stateKey = New-Item -Path $statePath -Force -ErrorAction Stop
		}
		New-ItemProperty -LiteralPath $statePath -Name $name -Value ($state | ConvertTo-Json -Compress) -PropertyType String -ErrorAction Stop | Out-Null
		Set-WinUtilStoreSearchAcl -Path $path -AclObject $acl
	}
	if ($Undo) {
		if ($null -eq $stateKey) { return }
		foreach ($name in @($stateKey.GetValueNames())) { . $updateTarget $name }
	} else {
		. $updateTarget '.'
		$catalogs = @(Get-ChildItem -LiteralPath $storeData -File -Force -ErrorAction Stop | Where-Object Name -like 'store*.db')
		foreach ($catalog in $catalogs) { . $updateTarget $catalog.Name }
	}
}

function Set-WinUtilStoreSearchAcl {
	param([string]$Path, [System.Security.AccessControl.FileSystemSecurity]$AclObject)

	$item = if ($AclObject -is [System.Security.AccessControl.DirectorySecurity]) {
		[System.IO.DirectoryInfo]::new($Path)
	} else {
		[System.IO.FileInfo]::new($Path)
	}
	try {
		if ($PSVersionTable.PSEdition -eq 'Core') {
			[System.IO.FileSystemAclExtensions]::SetAccessControl($item, $AclObject)
		} else {
			$item.SetAccessControl($AclObject)
		}
	} catch {
		throw
	}
}

$cttTweaks = [ordered]@{
	'Restore Point - Create' = @{
		Registry = @(
			New-CttValue 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' SystemRestorePointCreationFrequency DWord 0
		)
		Apply = { New-CttRestorePoint }
	}
	'Activity History - Disable' = @{
		Registry = @(
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' EnableActivityFeed DWord 1
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' PublishUserActivities DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' UploadUserActivities DWord 0
		)
	}
	'BitLocker - Disable' = @{
		Apply = { Disable-SystemDriveBitLocker }
		Default = {
			Write-Host '  Turn BitLocker on in the settings window if you want to use it.' -ForegroundColor Yellow
			Start-Process control.exe -ArgumentList '/name microsoft.bitlockerdriveencryption'
		}
	}
	'ConsumerFeatures - Disable' = @{
		Registry = @(
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' DisableWindowsConsumerFeatures DWord 1
		)
	}
	'Delivery Optimization - Disable' = @{
		Registry = @(
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' DODownloadMode DWord 0
		)
	}
	'Disk Cleanup - Run' = @{
		Apply = { Invoke-DiskCleanup }
	}
	'Hibernation - Disable' = @{
		Registry = @(
			New-CttValue 'HKLM:\System\CurrentControlSet\Control\Session Manager\Power' HibernateEnabled DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\FlyoutMenuSettings' ShowHibernateOption DWord 0
		)
		Apply = { Invoke-Tool powercfg.exe @('/hibernate', 'off') }
		Default = { Invoke-Tool powercfg.exe @('/hibernate', 'on') }
	}
	'Location Tracking - Disable' = @{
		Registry = @(
			New-CttValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location' Value String Deny Allow
			New-CttValue 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Sensor\Overrides\{BFA794E4-F964-4FDB-90F6-51056BFE4B44}' SensorPermissionState DWord 0 1
			New-CttValue 'HKLM:\SYSTEM\Maps' AutoUpdateEnabled DWord 0
		)
		Services = @(
			New-CttService lfsvc disabled Manual demand
		)
	}
	'Microsoft Store Recommended Search Results - Disable' = @{
		Apply = { Set-WinUtilStoreSearch }
		Default = { Set-WinUtilStoreSearch -Undo }
	}
	'Prevent Device Companion Apps' = @{
		Registry = @(
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Device Metadata' PreventDeviceMetadataFromNetwork DWord 1
		)
	}
	'Services - Set to Manual' = @{
		Services = @(
			New-CttService CscService disabled Manual demand
			New-CttService DiagTrack disabled Automatic auto
			New-CttService MapsBroker demand Automatic delayed-auto
			New-CttService StorSvc demand Automatic auto
			New-CttService SharedAccess disabled Automatic demand
		)
	}
	'Telemetry - Disable' = @{
		Registry = @(
			New-CttValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' Enabled DWord 0
			New-CttValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' TailoredExperiencesWithDiagnosticDataEnabled DWord 0
			New-CttValue 'HKCU:\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy' HasAccepted DWord 0
			New-CttValue 'HKCU:\Software\Microsoft\Input\TIPC' Enabled DWord 0
			New-CttValue 'HKCU:\Software\Microsoft\InputPersonalization' RestrictImplicitInkCollection DWord 1
			New-CttValue 'HKCU:\Software\Microsoft\InputPersonalization' RestrictImplicitTextCollection DWord 1
			New-CttValue 'HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore' HarvestContacts DWord 0
			New-CttValue 'HKCU:\Software\Microsoft\Personalization\Settings' AcceptedPrivacyPolicy DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection' AllowTelemetry DWord 0
			New-CttValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' Start_TrackProgs DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' PublishUserActivities DWord 0
			New-CttValue 'HKCU:\Software\Microsoft\Siuf\Rules' NumberOfSIUFInPeriod DWord 0
			New-CttValue 'HKCU:\Software\Microsoft\Siuf\Rules' PeriodInNanoSeconds QWord $null
		)
		Services = @(
			New-CttService DiagTrack disabled Automatic auto
			New-CttService WerSvc disabled Manual demand
		)
		Apply = {
			Set-DefenderSampleSubmission 2
			[Environment]::SetEnvironmentVariable('POWERSHELL_TELEMETRY_OPTOUT', '1', 'Machine')
		}
		Default = {
			Set-DefenderSampleSubmission 1
			[Environment]::SetEnvironmentVariable('POWERSHELL_TELEMETRY_OPTOUT', $null, 'Machine')
		}
	}
	'Temporary Files - Remove' = @{
		Apply = {
			Clear-Folder $env:TEMP
			Clear-Folder "$env:SystemRoot\Temp"
		}
	}
	'Widgets - Remove' = @{
		Apply = {
			Get-Process -Name *Widget* -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
			Remove-CttApp Microsoft.WidgetsPlatformRuntime, MicrosoftWindows.Client.WebExperience
		}
		Default = { Restore-Widgets }
	}
	'Windows Platform Binary Table (WPBT) - Disable' = @{
		Registry = @(
			New-CttValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' DisableWpbtExecution DWord 1
		)
	}
	'Background Apps - Disable' = @{
		Registry = @(
			New-CttValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' GlobalUserDisabled DWord 1
		)
	}
	'Razer Software Auto-Install - Disable' = @{
		Registry = @(
			New-CttValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching' SearchOrderConfig DWord 0 1
			New-CttValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Device Installer' DisableCoInstallers DWord 1
		)
		Apply = { Block-RazerInstaller }
		Default = { Unblock-RazerInstaller }
	}
	'Right-Click Menu Previous Layout - Enable' = @{
		Apply = { Set-WinUtilClassicContextMenu }
		Default = { Set-WinUtilClassicContextMenu -Undo }
	}
	'Teredo - Disable' = @{
		Registry = @(
			New-CttValue 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' DisabledComponents DWord 1
		)
		Apply = { Invoke-Tool netsh.exe @('interface', 'teredo', 'set', 'state', 'disabled') }
		Default = { Invoke-Tool netsh.exe @('interface', 'teredo', 'set', 'state', 'default') }
	}
	'Windows AI - Disable And Remove' = @{
		Registry = @(
			New-CttValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' SettingsPageVisibility String 'hide:aicomponents'
			New-CttValue 'HKLM:\SOFTWARE\Policies\WindowsNotepad' DisableAIFeatures DWord 1
		)
		Apply = { Disable-WindowsAI }
		Default = { Restore-WindowsAI }
	}
	'Microsoft Edge - Debloat' = @{
		Registry = @(
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\EdgeUpdate' CreateDesktopShortcutDefault DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' PersonalizationReportingEnabled DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge\ExtensionInstallBlocklist' 1 String ofefcgjbeghpigppfmkologfjadafddi
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' ShowRecommendationsEnabled DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' HideFirstRunExperience DWord 1
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' UserFeedbackAllowed DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' ConfigureDoNotTrack DWord 1
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' AlternateErrorPagesEnabled DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' EdgeCollectionsEnabled DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' EdgeShoppingAssistantEnabled DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' MicrosoftEdgeInsiderPromotionEnabled DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' ShowMicrosoftRewards DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' WebWidgetAllowed DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' DiagnosticData DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' EdgeAssetDeliveryServiceEnabled DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' WalletDonationEnabled DWord 0
			New-CttValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' DefaultBrowserSettingsCampaignEnabled DWord 0
		)
	}
	'Microsoft OneDrive - Remove' = @{
		Caution = $true
		Apply = {
			if (Test-OneDriveInstalled) {
				Remove-OneDrive
			}
			else {
				Write-Host '  OneDrive is not installed.' -ForegroundColor DarkGray
			}
		}
		Default = {
			if (-not (Test-OneDriveInstalled)) {
				Install-CttApp Microsoft.OneDrive winget
			}
			if (Get-ServiceStartup OneSyncSvc) {
				Set-ServiceStartup OneSyncSvc delayed-auto
			}
		}
	}
	'Microsoft Edge - Remove' = @{
		Caution = $true
		Apply = {
			if (Test-EdgeInstalled) {
				Remove-Edge
			}
			else {
				Write-Host '  Microsoft Edge is not installed.' -ForegroundColor DarkGray
			}
		}
		Default = {
			if (-not (Test-EdgeInstalled)) {
				Install-CttApp Microsoft.Edge winget
			}
		}
	}
}

$cttDns = @{
	IPv4 = '1.1.1.2', '1.0.0.2'
	IPv6 = '2606:4700:4700::1112', '2606:4700:4700::1002'
	Template = 'https://security.cloudflare-dns.com/dns-query'
}

$cttFailed = [ordered]@{}

function Write-CttResult([string]$Label, [string[]]$Errors) {
	if ($Errors) {
		$cttFailed[$Label] = $Errors -join ' '
		Write-Host "[FAILED] ${Label}: $($cttFailed[$Label])" -ForegroundColor Red
		return $false
	}
	Write-Host "[OK] $Label" -ForegroundColor Green
	return $true
}

function Invoke-CttTweak([string]$Name, [switch]$Default) {
	$tweak = $cttTweaks[$Name]
	if ($Default -and -not ($tweak.Registry -or $tweak.Services -or $tweak.Default)) {
		Write-Host "[SKIPPED] ${Name}: runs only once, nothing to restore." -ForegroundColor DarkGray
		return $true
	}
	$errors = @()
	foreach ($entry in $tweak.Registry) {
		try {
			Set-CttValue $entry -Default:$Default
		}
		catch {
			$errors += "$($entry.Name): $($_.Exception.Message)"
		}
	}
	foreach ($entry in $tweak.Services) {
		try {
			Set-CttService $entry -Default:$Default
		}
		catch {
			$errors += $_.Exception.Message
		}
	}
	$action = if ($Default) { $tweak.Default } else { $tweak.Apply }
	if ($action) {
		try {
			& $action | Out-Null
		}
		catch {
			$errors += $_.Exception.Message
		}
	}
	return Write-CttResult $Name $errors
}

function Set-CttDnsAdapter($Adapter, [switch]$Default) {
	$settings = "HKLM:\System\CurrentControlSet\Services\Dnscache\InterfaceSpecificParameters\$($Adapter.InterfaceGuid)\DohInterfaceSettings"
	foreach ($address in $cttDns.IPv4 + $cttDns.IPv6) {
		$path = "$settings\$(if ($address.Contains(':')) { 'Doh6' } else { 'Doh' })\$address"
		if (-not $Default) {
			New-Item -Path $path -Force | Out-Null
			New-ItemProperty -LiteralPath $path -Name DohFlags -PropertyType QWord -Value 1 -Force | Out-Null
		}
		elseif (Test-Path -LiteralPath $path) {
			Remove-Item -LiteralPath $path -Recurse -Force
		}
	}
	if ($Default) {
		Set-DnsClientServerAddress -InterfaceIndex $Adapter.ifIndex -ResetServerAddresses
		return
	}

	$expected = $cttDns.IPv4
	Set-DnsClientServerAddress -InterfaceIndex $Adapter.ifIndex -ServerAddresses $cttDns.IPv4
	$ipv6 = Get-NetAdapterBinding -Name $Adapter.Name -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue
	if (-not $ipv6 -or $ipv6.Enabled) {
		$expected += $cttDns.IPv6
		Set-DnsClientServerAddress -InterfaceIndex $Adapter.ifIndex -ServerAddresses $cttDns.IPv6
	}
	$current = @((Get-DnsClientServerAddress -InterfaceIndex $Adapter.ifIndex).ServerAddresses)
	if ($expected | Where-Object { $_ -notin $current }) {
		throw 'Windows did not take over the DNS servers.'
	}
}

function Set-CttDns([switch]$Default) {
	$label = if ($Default) { 'DNS - Automatic' } else { 'DNS - Cloudflare (Malware Blocking)' }
	$errors = @()
	try {
		foreach ($address in $cttDns.IPv4 + $cttDns.IPv6) {
			$known = Get-DnsClientDohServerAddress -ServerAddress $address -ErrorAction SilentlyContinue
			if ($known) {
				Remove-DnsClientDohServerAddress -ServerAddress $address -Confirm:$false
			}
			if (-not $Default) {
				Add-DnsClientDohServerAddress -ServerAddress $address -DohTemplate $cttDns.Template -AllowFallbackToUdp $false -AutoUpgrade $true | Out-Null
			}
		}
		$adapters = @(Get-NetAdapter | Where-Object Status -EQ 'Up')
		if ($adapters.Count -eq 0) {
			throw 'No active network adapter was found.'
		}
		foreach ($adapter in $adapters) {
			try {
				Set-CttDnsAdapter $adapter -Default:$Default
			}
			catch {
				$errors += "$($adapter.Name): $($_.Exception.Message)"
			}
		}
		Clear-DnsClientCache
	}
	catch {
		$errors += $_.Exception.Message
	}
	return Write-CttResult $label $errors
}

# Keys pressed while the restore point is created must not answer the question.
function Clear-KeyBuffer {
	while ([Console]::KeyAvailable) {
		[void][Console]::ReadKey($true)
	}
}

function Invoke-CttMenu {
	$Host.UI.RawUI.WindowTitle = 'CTT Tweaks'
	Clear-Host
	Write-Host '==========================================='
	Write-Host 'CTT Tweaks'
	Write-Host '==========================================='
	Write-Host ''
	Write-Host '1. Apply Tweaks (Recommended)'
	Write-Host '2. Apply Tweaks and remove OneDrive and Edge (CAUTION!)'
	Write-Host '3. Set CTT Tweaks to default'
	Write-Host '4. Manual (Choose Tweaks)'
	Write-Host '0. Exit'
	Write-Host ''
	Write-Host 'Select Option: ' -NoNewline
	$choice = Read-Choice '1', '2', '3', '4', '0'
	if ($choice -eq '0') {
		return 0
	}
	Write-Host ''

	$names = @($cttTweaks.Keys)
	$setDns = $true
	if ($choice -eq '1') {
		$names = @($names | Where-Object { -not $cttTweaks[$_].Caution })
	}
	elseif ($choice -eq '4') {
		$names = @($names | Where-Object { Confirm-TweakGroup $(if ($cttTweaks[$_].Caution) { "$_ (CAUTION!)" } else { $_ }) })
		$setDns = Confirm-TweakGroup 'DNS - Cloudflare (Malware Blocking)'
		Write-Host ''
	}

	$default = $choice -eq '3'
	foreach ($name in $names) {
		$succeeded = Invoke-CttTweak $name -Default:$default
		if (-not $succeeded -and -not $default -and $name -eq 'Restore Point - Create' -and ($names.Count -gt 1 -or $setDns)) {
			Clear-KeyBuffer
			if (-not (Confirm-TweakGroup 'There is no restore point. Continue anyway')) {
				Write-Host ''
				Write-Host 'Stopped, no tweak was applied.' -ForegroundColor Cyan
				Write-Host ''
				Write-Host 'Press any key to exit...' -ForegroundColor Gray
				[void][Console]::ReadKey($true)
				return 1
			}
		}
	}
	if ($setDns) {
		[void](Set-CttDns -Default:$default)
	}

	Write-Host ''
	if ($names.Count -eq 0 -and -not $setDns) {
		Write-Host 'Nothing was changed.' -ForegroundColor Gray
	}
	else {
		if ($names.Count -gt 0) {
			Restart-Explorer
		}
		if ($cttFailed.Count) {
			Write-Host "$($cttFailed.Count) step(s) failed:" -ForegroundColor Red
			foreach ($label in $cttFailed.Keys) {
				Write-Host "  ${label}: $($cttFailed[$label])" -ForegroundColor Red
			}
		}
		Write-Host 'Restart Windows so that all settings take effect.' -ForegroundColor Cyan
	}
	Write-Host ''
	Write-Host 'Press any key to exit...' -ForegroundColor Gray
	[void][Console]::ReadKey($true)
	return [int]($cttFailed.Count -gt 0)
}

exit (Invoke-CttMenu)
