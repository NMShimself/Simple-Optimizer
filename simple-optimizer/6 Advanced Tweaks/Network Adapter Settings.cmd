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

$ErrorActionPreference = 'Stop'
$tweakTitle = 'Network Adapter Power Savings and Wake'

function Get-SavedAdapter($Tweak) {
	$adapter = Get-NetAdapter -Physical -IncludeHidden |
		Where-Object { [guid]$_.InterfaceGuid -eq [guid]$Tweak.AdapterGuid } |
		Select-Object -First 1
	if (-not $adapter) {
		throw 'The original network adapter is unavailable.'
	}
	$adapter
}

function Get-AdapterProperty($Adapter, $Keyword) {
	$escapedName = [WildcardPattern]::Escape($Adapter.Name)
	Get-NetAdapterAdvancedProperty -Name $escapedName -IncludeHidden -AllProperties |
		Where-Object RegistryKeyword -EQ $Keyword | Select-Object -First 1
}

function Get-AdapterPowerEntry($Tweak) {
	$entry = Get-CimInstance -Namespace root/WMI -ClassName MSPower_DeviceEnable |
		Where-Object InstanceName -EQ $Tweak.InstanceName | Select-Object -First 1
	if (-not $entry) {
		throw 'The original adapter power management entry is unavailable.'
	}
	$entry
}

function Read-NetworkTweak($Tweak) {
	switch ($Tweak.Kind) {
		'AdapterProperty' {
			$property = Get-AdapterProperty (Get-SavedAdapter $Tweak) $Tweak.Keyword
			if ($null -eq $property -or $null -eq $property.RegistryValue) {
				throw 'The driver no longer reports this property.'
			}
			$property.RegistryValue
		}
		'AdapterPower' { (Get-AdapterPowerEntry $Tweak).Enable }
		default { throw "Unsupported adapter setting kind '$($Tweak.Kind)'." }
	}
}

function Write-NetworkTweak($Tweak, $Value) {
	switch ($Tweak.Kind) {
		'AdapterProperty' {
			$property = Get-AdapterProperty (Get-SavedAdapter $Tweak) $Tweak.Keyword
			Set-NetAdapterAdvancedProperty -InputObject $property -RegistryValue ([string[]]@($Value)) -NoRestart
		}
		'AdapterPower' { Set-CimInstance -InputObject (Get-AdapterPowerEntry $Tweak) -Property @{ Enable = [bool]$Value } }
		default { throw "Unsupported adapter setting kind '$($Tweak.Kind)'." }
	}
}

function Get-AdapterPowerTweaks($Adapters) {
	try {
		$entries = @(Get-CimInstance -Namespace root/WMI -ClassName MSPower_DeviceEnable)
	}
	catch {
		Write-Warning "Adapter power management is unavailable: $($_.Exception.Message)"
		return
	}
	foreach ($adapter in $Adapters) {
		$deviceId = [string]$adapter.PnPDeviceID
		$matchesForAdapter = @()
		if ($deviceId) {
			$instancePattern = '^' + [regex]::Escape($deviceId) + '(_\d+)?$'
			$matchesForAdapter = @($entries | Where-Object InstanceName -Match $instancePattern)
		}
		if ($matchesForAdapter.Count -ne 1 -or $null -eq $matchesForAdapter[0].Enable) {
			Write-Warning "$($adapter.Name): the Device Manager power checkbox is unavailable."
			continue
		}
		[pscustomobject]@{
			Kind = 'AdapterPower'
			Label = "$($adapter.Name): allow Windows to turn off the adapter"
			InstanceName = $matchesForAdapter[0].InstanceName
			Target = $false
		}
	}
}

function Get-AdapterPropertyTweaks($Adapter, $Values) {
	$name = [WildcardPattern]::Escape($Adapter.Name)
	try {
		$properties = @(Get-NetAdapterAdvancedProperty -Name $name -IncludeHidden -AllProperties)
	}
	catch {
		Write-Warning "$($Adapter.Name): could not read advanced driver settings. $($_.Exception.Message)"
		return
	}
	$supported = 0
	foreach ($keyword in $Values.Keys) {
		$property = $properties | Where-Object RegistryKeyword -EQ $keyword | Select-Object -First 1
		if ($null -eq $property -or $null -eq $property.RegistryValue) {
			continue
		}
		$target = $Values[$keyword]
		if ($property.ValidRegistryValues -and $target -notin $property.ValidRegistryValues) {
			Write-Warning "$($Adapter.Name): $keyword does not support value $target."
			continue
		}
		$supported++
		[pscustomobject]@{
			Kind = 'AdapterProperty'
			Label = "$($Adapter.Name): $keyword"
			AdapterGuid = ([guid]$Adapter.InterfaceGuid).ToString('B')
			Keyword = $keyword
			Target = $target
		}
	}
	if ($supported -eq 0) {
		Write-Warning "$($Adapter.Name): the driver does not expose any of the requested advanced properties."
	}
}

function Get-TweakPlan {
	$adapters = @(Get-NetAdapter -Physical | Where-Object { $_.ifIndex -gt 0 -and $_.InterfaceGuid })
	if ($adapters.Count -eq 0) {
		Write-Warning 'No physical network adapters were found.'
		return
	}

	$powerValues = [ordered]@{}
	foreach ($keyword in 'AdvancedEEE', '*EEE', 'EEELinkAdvertisement', 'SipsEnabled', 'ULPMode',
		'GigaLite', 'EnableGreenEthernet', 'PowerSavingMode', 'S5WakeOnLan', '*WakeOnMagicPacket',
		'*WakeOnMagicPacketFromS5', '*ModernStandbyWoLMagicPacket', '*WakeOnPattern', 'WakeOnLink') {
		$powerValues[$keyword] = '0'
	}
	foreach ($adapter in $adapters) {
		Get-AdapterPropertyTweaks $adapter $powerValues
	}
	Get-AdapterPowerTweaks $adapters
}

function Test-TweakState($Tweak, $Actual, $Expected, $Action) {
	$actualValues = @($Actual)
	$expectedValues = @($Expected)
	if ($actualValues.Count -ne $expectedValues.Count) {
		return $false
	}
	for ($i = 0; $i -lt $actualValues.Count; $i++) {
		if ([string]$actualValues[$i] -cne [string]$expectedValues[$i]) {
			return $false
		}
	}
	return $true
}

function Get-PendingTweaks($Plan) {
	foreach ($tweak in $Plan) {
		$previous = Read-NetworkTweak $tweak
		if (Test-TweakState $tweak $previous $tweak.Target Apply) {
			continue
		}
		Add-Member -InputObject $tweak -NotePropertyName Previous -NotePropertyValue $previous
		$tweak
	}
}

function Invoke-TweakChanges($Changes, [ValidateSet('Apply', 'Restore')][string]$Action) {
	$failures = 0
	foreach ($tweak in $Changes) {
		$expected = $tweak.Target
		if ($Action -eq 'Restore') {
			$expected = $tweak.Previous
		}
		try {
			if (-not (Test-TweakState $tweak (Read-NetworkTweak $tweak) $expected $Action)) {
				Write-NetworkTweak $tweak $expected
				if (-not (Test-TweakState $tweak (Read-NetworkTweak $tweak) $expected $Action)) {
					throw 'The driver did not report the expected value.'
				}
			}
			Write-Host "[OK] $($tweak.Label)" -ForegroundColor Green
		}
		catch {
			$failures++
			Write-Host "[FAILED] $($tweak.Label): $($_.Exception.Message)" -ForegroundColor Red
		}
	}
	if ($failures) {
		throw "$failures setting(s) failed. The backup remains available."
	}
}

function Get-BackupMachineId {
	Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name MachineGuid
}

function Get-BackupUserSid {
	[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
}

function Save-Backup($BackupFolder, $Changes) {
	$snapshot = [pscustomobject]@{
		Version = 2
		Script = $tweakTitle
		Machine = Get-BackupMachineId
		UserSid = Get-BackupUserSid
		Changes = $Changes
	}
	[void][IO.Directory]::CreateDirectory($BackupFolder)
	$name = '{0:yyyyMMdd-HHmmss-fff}-{1}' -f [datetime]::UtcNow, [guid]::NewGuid().ToString('N').Substring(0, 8)
	$backupPath = Join-Path $BackupFolder "$name.clixml"
	$pendingPath = Join-Path $BackupFolder "$name.pending"
	$snapshot | Export-Clixml -LiteralPath $pendingPath -Depth 8
	$saved = Import-Clixml -LiteralPath $pendingPath
	if ($saved.Changes.Count -ne $Changes.Count -or $saved.Machine -ne $snapshot.Machine -or
		$saved.UserSid -ne $snapshot.UserSid -or $saved.Script -ne $snapshot.Script) {
		throw 'Backup verification failed. No settings were changed.'
	}
	for ($i = 0; $i -lt $Changes.Count; $i++) {
		if (-not (Test-TweakState $Changes[$i] $saved.Changes[$i].Previous $Changes[$i].Previous Apply)) {
			throw "Could not verify the backup for $($Changes[$i].Label). No settings were changed."
		}
	}
	[IO.File]::Move($pendingPath, $backupPath)
	$backupPath
}

function Restore-Backup($BackupFolder, $ScriptFolder) {
	$available = @()
	if (Test-Path -LiteralPath $BackupFolder -PathType Container) {
		$available += @(Get-ChildItem -LiteralPath $BackupFolder -File -Filter '*.clixml' |
			Where-Object { $_.Name -notlike '*.restored.clixml' } |
			ForEach-Object { [pscustomobject]@{ Stamp = $_.BaseName; Path = $_.FullName; PreviousLayout = $false } })
	}

	# Also read snapshots saved by the previous version, without loading its executable files.
	$previousFolder = Join-Path (Split-Path -LiteralPath $ScriptFolder) ('Backup\' + $tweakTitle)
	if (Test-Path -LiteralPath $previousFolder -PathType Container) {
		$available += @(Get-ChildItem -LiteralPath $previousFolder -Directory | ForEach-Object {
			$statePath = Join-Path $_.FullName 'State.clixml'
			if ((Test-Path -LiteralPath $statePath -PathType Leaf) -and
				-not (Test-Path -LiteralPath (Join-Path $_.FullName 'Restored.txt'))) {
				[pscustomobject]@{ Stamp = $_.Name; Path = $statePath; PreviousLayout = $true }
			}
		})
	}

	$backup = $available | Sort-Object Stamp -Descending | Select-Object -First 1
	if (-not $backup) {
		throw 'No backup from this menu is available. If you have an older .reg export, it contains only part of the original state.'
	}
	$snapshot = Import-Clixml -LiteralPath $backup.Path
	$validVersion = if ($backup.PreviousLayout) { $snapshot.Version -eq 1 }
		else { $snapshot.Version -eq 2 -and $snapshot.Script -eq $tweakTitle }
	if (-not $validVersion -or $snapshot.Machine -ne (Get-BackupMachineId) -or
		$snapshot.UserSid -ne (Get-BackupUserSid) -or -not $snapshot.Changes) {
		throw 'This backup is invalid or belongs to a different script, PC, or Windows account.'
	}

	Write-Host "Restoring from $($backup.Path)" -ForegroundColor Cyan
	$changes = @($snapshot.Changes)
	[array]::Reverse($changes)
	Invoke-TweakChanges $changes -Action Restore
	if ($backup.PreviousLayout) {
		$marker = Join-Path (Split-Path -LiteralPath $backup.Path) 'Restored.txt'
		Set-Content -LiteralPath $marker -Value ([datetime]::UtcNow.ToString('o')) -Encoding Ascii
	}
	else {
		$completedPath = [IO.Path]::ChangeExtension($backup.Path, '.restored.clixml')
		[IO.File]::Move($backup.Path, $completedPath)
	}
}

function Invoke-TweakMenu {
	$scriptFolder = Split-Path -LiteralPath $env:SIMPLE_OPTIMIZER_ENTRY
	$backupFolder = Join-Path $scriptFolder ('Backup\' + $tweakTitle)
	$Host.UI.RawUI.WindowTitle = $tweakTitle
	Clear-Host
	Write-Host '====================================='
	Write-Host $tweakTitle
	Write-Host '====================================='
	Write-Host ''
	Write-Host '1. Apply Tweaks'
	Write-Host '3. Backup (Restore Previous Settings)'
	Write-Host '0. Exit'
	Write-Host ''
	Write-Host 'Select Option: ' -NoNewline
	do {
		$choice = [Console]::ReadKey($true).KeyChar
	} until ($choice -in '1', '3', '0')
	Write-Host $choice
	if ($choice -eq '0') {
		return
	}

	$mutex = [Threading.Mutex]::new($false, 'Global\SimpleOptimizer-TweakState')
	$locked = $false
	$exitCode = 0
	try {
		try {
			$locked = $mutex.WaitOne(0)
		}
		catch [Threading.AbandonedMutexException] {
			$locked = $true
		}
		if (-not $locked) {
			throw 'Another Simple Optimizer backup, apply or restore is running.'
		}
		if ($choice -eq '3') {
			Restore-Backup $backupFolder $scriptFolder
			Write-Host 'Previous settings restored. Restart Windows for settings that require it.' -ForegroundColor Green
		}
		else {
			$plan = @(Get-TweakPlan)
			if ($plan.Count -eq 0) {
				throw 'This script found no supported settings to apply.'
			}
			$changes = @(Get-PendingTweaks $plan)
			if ($changes.Count -eq 0) {
				Write-Host 'All supported settings already match.' -ForegroundColor Green
			}
			else {
				$backupPath = Save-Backup $backupFolder $changes
				Write-Host "Backup saved to $backupPath" -ForegroundColor Cyan
				Invoke-TweakChanges $changes -Action Apply
				Write-Host 'Changes verified. Restart Windows for settings that require it.' -ForegroundColor Green
			}
		}
	}
	catch {
		Write-Host $_.Exception.Message -ForegroundColor Red
		$exitCode = 1
	}
	finally {
		if ($locked) {
			$mutex.ReleaseMutex()
		}
		$mutex.Dispose()
	}

	Write-Host ''
	Write-Host 'Press any key to exit...' -ForegroundColor Gray
	[void][Console]::ReadKey($true)
	exit $exitCode
}

Invoke-TweakMenu
