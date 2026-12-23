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
$tweakTitle = 'Windows Settings'

function New-RegistryTweak {
	param([string]$Path, [string]$Name, [string]$Type, $Value)

	switch ($Type) {
		'DWord' {
			$number = [long]$Value
			if ($number -gt [int]::MaxValue) {
				$number -= 4294967296L
			}
			$Value = [int]$number
		}
		'Binary' {
			if ($Value -is [string]) {
				$Value = [byte[]]@(for ($i = 0; $i -lt $Value.Length; $i += 2) {
					[Convert]::ToByte($Value.Substring($i, 2), 16)
				})
			}
		}
	}

	if ($Path -notmatch '^(HKEY_LOCAL_MACHINE|HKEY_CURRENT_USER)\\(.+)$') {
		throw "Unsupported registry path: $Path"
	}
	[pscustomobject]@{
		Kind = 'Registry'
		Label = "$Path :: $Name"
		Hive = $Matches[1]
		Key = $Matches[2]
		Name = $Name
		Target = [pscustomobject]@{ Type = $Type; Value = $Value }
	}
}

function Get-RegistryHive($Name) {
	if ($Name -eq 'HKEY_CURRENT_USER') {
		[Microsoft.Win32.Registry]::CurrentUser
	}
	else {
		[Microsoft.Win32.Registry]::LocalMachine
	}
}

function Read-RegistryTweak($Tweak) {
	$hive = Get-RegistryHive $Tweak.Hive
	$key = $hive.OpenSubKey($Tweak.Key)
	if ($null -eq $key) {
		return [pscustomobject]@{ Type = ''; Value = $null }
	}
	try {
		if ($key.GetValueNames() -notcontains $Tweak.Name) {
			return [pscustomobject]@{ Type = ''; Value = $null }
		}
		$type = [string]$key.GetValueKind($Tweak.Name)
		if ($type -notin 'String', 'ExpandString', 'Binary', 'DWord', 'MultiString', 'QWord', 'None') {
			throw "Cannot safely restore registry value type '$type'."
		}
		[pscustomobject]@{
			Type = $type
			Value = $key.GetValue($Tweak.Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
		}
	}
	finally {
		$key.Dispose()
	}
}

function Get-MissingRegistryKeys($Tweak) {
	$hive = Get-RegistryHive $Tweak.Hive
	$path = $Tweak.Key
	while ($path) {
		$key = $hive.OpenSubKey($path)
		if ($null -ne $key) {
			$key.Dispose()
			return
		}
		$path
		$lastSeparator = $path.LastIndexOf('\')
		if ($lastSeparator -lt 0) {
			return
		}
		$path = $path.Substring(0, $lastSeparator)
	}
}

function Write-RegistryTweak($Tweak, $State) {
	$hive = Get-RegistryHive $Tweak.Hive
	if ($State.Type) {
		$key = $hive.CreateSubKey($Tweak.Key)
	}
	else {
		$key = $hive.OpenSubKey($Tweak.Key, $true)
	}
	if ($null -eq $key) {
		return
	}
	try {
		switch ($State.Type) {
			'' { $key.DeleteValue($Tweak.Name, $false) }
			'Binary' { $key.SetValue($Tweak.Name, [byte[]]$State.Value, 'Binary') }
			'None' { $key.SetValue($Tweak.Name, [byte[]]$State.Value, 'None') }
			'MultiString' { $key.SetValue($Tweak.Name, [string[]]$State.Value, 'MultiString') }
			default { $key.SetValue($Tweak.Name, $State.Value, $State.Type) }
		}
	}
	finally {
		$key.Dispose()
	}
}

function Remove-EmptyBackupKeys($Tweak) {
	$hive = Get-RegistryHive $Tweak.Hive
	foreach ($path in $Tweak.MissingKeys) {
		$key = $hive.OpenSubKey($path)
		if ($null -eq $key) {
			continue
		}
		try {
			$empty = $key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0
		}
		finally {
			$key.Dispose()
		}
		if ($empty) {
			$hive.DeleteSubKey($path, $false)
		}
	}
}

function Confirm-TweakGroup([string]$Label) {
	Write-Host "${Label}? (Y/N): " -NoNewline
	do {
		$answer = [Console]::ReadKey($true).KeyChar
	} until ($answer -in 'Y', 'N')
	Write-Host $answer
	return $answer -eq 'Y'
}

function Get-TweakPlan([switch]$Manual) {
	$groups = [ordered]@{
		'Turn off transparency effects' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' DWord 0
		}
		'Apply Start menu preferences' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Start_TrackDocs' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Start_AccountNotifications' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Start_IrisRecommendations' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Start_RecoPersonalizedSites' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Start_TrackProgs' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Start_ShowRecentlyAddedApps' DWord 1
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Start' 'VisiblePlaces' Binary '86087352aa5143429f7b2776584659d4'
		}
		'Turn off Delivery Optimization peer downloads' = {
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config' 'DODownloadMode' DWord 0
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Settings' 'DownloadMode' DWord 0
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode' DWord 0
		}
		'Turn off app sharing across devices' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\CDP' 'CdpSessionUserAuthzPolicy' DWord 0
		}
		'Reduce recommendations, offers and activity sharing' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Control Panel\International\User Profile' 'HttpAcceptLanguageOptOut' DWord 1
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Privacy\ActivityFeed' 'PublishUserActivities' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338393Enabled' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-353694Enabled' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-353696Enabled' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\SystemSettings\AccountNotifications' 'EnableAccountNotifications' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\InputPersonalization\TrainedDataStore' 'HarvestContacts' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\InputPersonalization\TrainedDataStore' 'HarvestTextInput' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Personalization\Settings' 'AcceptedPrivacyPolicy' DWord 0
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\EdgeUI' 'DisableMFUTracking' DWord 1
			New-RegistryTweak 'HKEY_CURRENT_USER\SOFTWARE\Policies\Microsoft\Windows\EdgeUI' 'DisableMFUTracking' DWord 1
		}
		'Turn off inking and typing personalization' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\InputPersonalization' 'RestrictImplicitInkCollection' DWord 1
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\InputPersonalization' 'RestrictImplicitTextCollection' DWord 1
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\CPSS\Store\InkingAndTypingPersonalization' 'Value' DWord 0
		}
		'Restrict diagnostics and feedback' = {
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Siuf\Rules' 'NumberOfSIUFInPeriod' DWord 0
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' 'LetAppsGetDiagnosticInfo' DWord 2
		}
		'Block access to Windows text and image generation' = {
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' 'LetAppsAccessSystemAIModels' DWord 2
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\generativeAI' 'Value' String 'Deny'
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\generativeAI' 'Value' String 'Deny'
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\systemAIModels' 'Value' String 'Deny'
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\systemAIModels' 'Value' String 'Deny'
		}
		'Turn off Bing and account search' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Search' 'AllowCloudSearch' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsMSACloudSearchEnabled' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsAADCloudSearchEnabled' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsDynamicSearchBoxEnabled' DWord 0
		}
		'Turn off Cross-Device Resume' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\CDP' 'RomeSdkChannelUserAuthzPolicy' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\CDP' 'EnableRemoteLaunchToast' DWord 1
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\FeatureManagement\Overrides\8\1387020943' 'EnabledStateOptions' DWord 0
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\FeatureManagement\Overrides\8\1387020943' 'EnabledState' DWord 1
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\FeatureManagement\Overrides\8\1387020943' 'Variant' DWord 0
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\FeatureManagement\Overrides\8\1387020943' 'VariantPayload' DWord 0
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\FeatureManagement\Overrides\8\1387020943' 'VariantPayloadKind' DWord 0
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\FeatureManagement\Overrides\8\1387020943' 'TelemetryFlags' DWord 1
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\CrossDeviceResume\Configuration' 'IsResumeAllowed' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\CrossDeviceResume\Configuration' 'IsOneDriveResumeAllowed' DWord 0
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\PolicyManager\default\Connectivity\DisableCrossDeviceResume' 'value' DWord 1
		}
		'Turn off Nearby Sharing' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\CDP' 'NearShareChannelUserAuthzPolicy' DWord 0
		}
		'Turn off suggested actions' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'DisableSuggestedActions' DWord 1
		}
		'Turn off AutoPlay' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\AutoplayHandlers' 'DisableAutoplay' DWord 1
		}
		'Turn off Dynamic Lighting' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Lighting' 'AmbientLightingEnabled' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Lighting' 'EffectType' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Lighting' 'EffectMode' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Lighting' 'ControlledByForegroundApp' DWord 0
		}
		'Turn on Game Mode' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\GameBar' 'AutoGameModeEnabled' DWord 1
		}
		'Turn off Game DVR and capture' = {
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\System\GameConfigStore' 'GameDVR_Enabled' DWord 0
		}
		'Turn off Game Bar controller shortcuts' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\SOFTWARE\Microsoft\GameBar' 'UseNexusForGameBarEnabled' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\SOFTWARE\Microsoft\GameBar' 'GamepadNexusChordEnabled' DWord 0
		}
		'Turn on GPU scheduling and windowed game optimizations' = {
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' DWord 2
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings' String 'SwapEffectUpgradeEnable=1;'
		}
		'Turn off mobile device integration' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Mobility' 'CrossDeviceEnabled' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Mobility' 'OptedIn' DWord 0
		}
		'Turn on dark mode' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'AppsUseLightTheme' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'SystemUsesLightTheme' DWord 0
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'ColorPrevalence' DWord 0
		}
		'Turn off mouse acceleration and the background polling cap' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Control Panel\Mouse' 'MouseSpeed' String '0'
			New-RegistryTweak 'HKEY_CURRENT_USER\Control Panel\Mouse' 'MouseThreshold1' String '0'
			New-RegistryTweak 'HKEY_CURRENT_USER\Control Panel\Mouse' 'MouseThreshold2' String '0'
			New-RegistryTweak 'HKEY_CURRENT_USER\Control Panel\Mouse' 'MouseSensitivity' String '10'
			New-RegistryTweak 'HKEY_CURRENT_USER\Control Panel\Mouse' 'RawMouseThrottleEnabled' DWord 0
		}
		'Turn off ink and touch prediction' = {
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\TouchPrediction' 'Latency' DWord 0
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\TouchPrediction' 'SampleTime' DWord 0
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\WindowsInkWorkspace' 'AllowWindowsInkWorkspace' DWord 0
		}
		'Turn off OneDrive sync' = {
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSyncNGSC' DWord 1
		}
		'Show file name extensions' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'HideFileExt' DWord 0
		}
		'Show hidden files and folders' = {
			New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Hidden' DWord 1
		}
		'Enable long paths for supported apps' = {
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\FileSystem' 'LongPathsEnabled' DWord 1
		}
		'Enable BSoD Verbose Mode' = {
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\CrashControl' 'DisplayParameters' DWord 1
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\CrashControl' 'DisableEmoticon' DWord 1
		}
		'Enable Logon Verbose Mode' = {
			New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' 'VerboseStatus' DWord 1
		}
	}

	foreach ($group in $groups.GetEnumerator()) {
		if (-not $Manual -or (Confirm-TweakGroup $group.Key)) {
			& $group.Value
		}
	}
}

function Test-RegistryState($Actual, $Expected) {
	if ($Actual.Type -ne $Expected.Type) {
		return $false
	}
	$actualValues = @($Actual.Value)
	$expectedValues = @($Expected.Value)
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

function Test-TweakState($Tweak, $Actual, $Expected, $Action) {
	Test-RegistryState $Actual $Expected
}

function Get-PendingTweaks($Plan) {
	foreach ($tweak in $Plan) {
		$previous = Read-RegistryTweak $tweak
		if (Test-RegistryState $previous $tweak.Target) {
			continue
		}
		Add-Member -InputObject $tweak -NotePropertyName Previous -NotePropertyValue $previous
		Add-Member -InputObject $tweak -NotePropertyName MissingKeys -NotePropertyValue @(Get-MissingRegistryKeys $tweak)
		$tweak
	}
}

function Invoke-TweakChanges($Changes, [ValidateSet('Apply', 'Restore')][string]$Action) {
	$failures = 0
	foreach ($tweak in $Changes) {
		$expected = if ($Action -eq 'Apply') { $tweak.Target } else { $tweak.Previous }
		try {
			if ($tweak.Kind -ne 'Registry') {
				throw 'This backup entry is not a registry setting.'
			}
			if (-not (Test-RegistryState (Read-RegistryTweak $tweak) $expected)) {
				Write-RegistryTweak $tweak $expected
				if (-not (Test-RegistryState (Read-RegistryTweak $tweak) $expected)) {
					throw 'Windows did not report the expected registry value.'
				}
			}
			if ($Action -eq 'Restore') {
				Remove-EmptyBackupKeys $tweak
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
	Write-Host '4. Manual (Choose Tweaks)'
	Write-Host '0. Exit'
	Write-Host ''
	Write-Host 'Select Option: ' -NoNewline
	do {
		$choice = [Console]::ReadKey($true).KeyChar
	} until ($choice -in '1', '3', '4', '0')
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
			$plan = @(Get-TweakPlan -Manual:($choice -eq '4'))
			$changes = @(Get-PendingTweaks $plan)
			if ($plan.Count -eq 0) {
				Write-Host 'No tweaks selected.' -ForegroundColor Cyan
			}
			elseif ($changes.Count -eq 0) {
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
