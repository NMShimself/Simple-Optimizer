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

$tcpGlobalTarget = [ordered]@{
	rss = 'enabled'
	autotuninglevel = 'normal'
	ecncapability = 'disabled'
	timestamps = 'disabled'
	initialrto = '2000'
	rsc = 'disabled'
	nonsackrttresiliency = 'disabled'
	maxsynretransmissions = '2'
}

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

function Invoke-Netsh {
	param([string[]]$Arguments)

	$output = & (Join-Path $env:SystemRoot 'System32\netsh.exe') @Arguments
	if ($LASTEXITCODE -ne 0) {
		throw "netsh $($Arguments -join ' ') failed ($LASTEXITCODE): $($output -join ' ')"
	}
	$output
}

function Get-TcpGlobalState($Names) {
	# The dump uses invariant argument names. Never execute it, as it includes a reset.
	$dump = @(Invoke-Netsh @('interface', 'tcp', 'dump') | Where-Object { $_ -match '^\s*set global\s' })
	if ($dump.Count -ne 1) {
		throw 'Could not identify the TCP global settings in the netsh dump.'
	}
	$fields = @([regex]::Matches($dump[0], '(\w+)=(\S+)'))
	$activeRows = @(Invoke-Netsh @('interface', 'tcp', 'show', 'global', 'store=active') |
		ForEach-Object { if ($_ -match '^\s*[^:]+:\s*(\S+)\s*$') { $Matches[1] } })
	$savedRows = @(Invoke-Netsh @('interface', 'tcp', 'show', 'global', 'store=persistent') |
		ForEach-Object { if ($_ -match '^\s*[^:]+:\s*(\S+)\s*$') { $Matches[1] } })
	if ($activeRows.Count -ne $fields.Count -or $savedRows.Count -ne $fields.Count) {
		throw 'Windows returned an unrecognized TCP global format.'
	}

	$active = @{}
	$persistent = @{}
	for ($i = 0; $i -lt $fields.Count; $i++) {
		if ($activeRows[$i] -ne $fields[$i].Groups[2].Value) {
			throw 'The TCP global dump and active values did not agree. Retry when settings are stable.'
		}
		$name = $fields[$i].Groups[1].Value
		$active[$name] = $activeRows[$i].ToLowerInvariant()
		$persistent[$name] = $savedRows[$i].ToLowerInvariant()
	}
	foreach ($name in $Names) {
		if (-not $active.ContainsKey($name)) {
			throw "Windows did not report TCP global setting '$name'."
		}
	}
	[pscustomobject]@{
		Active = @(foreach ($name in $Names) { $active[$name] })
		Persistent = @(foreach ($name in $Names) { $persistent[$name] })
	}
}

function Read-NetworkTweak($Tweak) {
	switch ($Tweak.Kind) {
		'TcpGlobal' { Get-TcpGlobalState $Tweak.Names }
		'TcpInternet' {
			$setting = Get-NetTCPSetting -SettingName Internet
			if ($null -eq $setting.MinRtoMs -or [string]::IsNullOrWhiteSpace([string]$setting.CongestionProvider)) {
				throw 'Windows did not report the Internet TCP template.'
			}
			([string]$setting.CongestionProvider).ToLowerInvariant()
			[string]$setting.MinRtoMs
		}
		'HopLimit' {
			if ($Tweak.Family -eq 'IPv4') {
				(Get-NetIPv4Protocol).DefaultHopLimit
			}
			else {
				(Get-NetIPv6Protocol).DefaultHopLimit
			}
		}
		'Mtu' {
			$adapter = Get-SavedAdapter $Tweak
			foreach ($store in 'PersistentStore', 'ActiveStore') {
				$ip = Get-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily $Tweak.Family -PolicyStore $store
				if ($null -eq $ip.NlMtuBytes) {
					throw "Windows did not report an MTU in $store."
				}
				$ip.NlMtuBytes
			}
		}
		'AdapterProperty' {
			$property = Get-AdapterProperty (Get-SavedAdapter $Tweak) $Tweak.Keyword
			if ($null -eq $property -or $null -eq $property.RegistryValue) {
				throw 'The driver no longer reports this property.'
			}
			$property.RegistryValue
		}
		'AdapterPower' { (Get-AdapterPowerEntry $Tweak).Enable }
		default { throw "Unsupported network setting kind '$($Tweak.Kind)'." }
	}
}

function Write-NetworkTweak($Tweak, $Value, $Action) {
	switch ($Tweak.Kind) {
		'TcpGlobal' {
			$current = Get-TcpGlobalState $Tweak.Names
			$arguments = @('interface', 'tcp', 'set', 'global')
			for ($i = 0; $i -lt $Tweak.Names.Count; $i++) {
				$name = $Tweak.Names[$i]
				$setting = $Value.Persistent[$i]
				if ($current.Persistent[$i] -eq $setting -and
					($Action -eq 'Restore' -or $current.Active[$i] -eq $Value.Active[$i])) {
					continue
				}
				if ($name -eq 'timestamps' -and $setting -eq 'allowed') {
					$setting = 'default'
				}
				$arguments += "$name=$setting"
			}
			if ($arguments.Count -gt 4) {
				Invoke-Netsh $arguments | Out-Null
			}
		}
		'TcpInternet' {
			$current = @(Read-NetworkTweak $Tweak)
			$arguments = @('interface', 'tcp', 'set', 'supplemental', 'template=internet')
			if ($current[0] -ne $Value[0]) {
				$arguments += "congestionprovider=$($Value[0])"
			}
			if ($current[1] -ne $Value[1]) {
				$arguments += "minrto=$($Value[1])"
			}
			if ($arguments.Count -gt 5) {
				Invoke-Netsh $arguments | Out-Null
			}
		}
		'HopLimit' {
			if ($Tweak.Family -eq 'IPv4') {
				Set-NetIPv4Protocol -DefaultHopLimit $Value
			}
			else {
				Set-NetIPv6Protocol -DefaultHopLimit $Value
			}
		}
		'Mtu' {
			$adapter = Get-SavedAdapter $Tweak
			$i = 0
			foreach ($store in 'PersistentStore', 'ActiveStore') {
				$ip = Get-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily $Tweak.Family -PolicyStore $store
				if ($ip.NlMtuBytes -ne $Value[$i]) {
					Set-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily $Tweak.Family -PolicyStore $store -NlMtuBytes $Value[$i]
				}
				$i++
			}
		}
		'AdapterProperty' {
			$property = Get-AdapterProperty (Get-SavedAdapter $Tweak) $Tweak.Keyword
			Set-NetAdapterAdvancedProperty -InputObject $property -RegistryValue ([string[]]@($Value)) -NoRestart
		}
		'AdapterPower' { Set-CimInstance -InputObject (Get-AdapterPowerEntry $Tweak) -Property @{ Enable = [bool]$Value } }
		default { throw "Unsupported network setting kind '$($Tweak.Kind)'." }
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

function Confirm-TweakGroup([string]$Label) {
	Write-Host "${Label}? (Y/N): " -NoNewline
	do {
		$answer = [Console]::ReadKey($true).KeyChar
	} until ($answer -in 'Y', 'N')
	Write-Host $answer
	return $answer -eq 'Y'
}

function Read-Tweak($Tweak) {
	if ($Tweak.Kind -eq 'Registry') {
		Read-RegistryTweak $Tweak
	}
	else {
		Read-NetworkTweak $Tweak
	}
}

function Test-TweakState($Tweak, $Actual, $Expected, [string]$Action) {
	if ($Tweak.Kind -eq 'Registry') {
		if ($Actual.Type -ne $Expected.Type) {
			return $false
		}
		$Actual = $Actual.Value
		$Expected = $Expected.Value
	}
	elseif ($Tweak.Kind -eq 'TcpGlobal') {
		if ($Action -eq 'Restore') {
			# netsh has no separate setter for the transient TCP global store.
			return Test-TweakState $null $Actual.Persistent $Expected.Persistent $Action
		}
		return (Test-TweakState $null $Actual.Persistent $Expected.Persistent $Action) -and
			(Test-TweakState $null $Actual.Active $Expected.Active $Action)
	}

	$actualValues = @($Actual)
	$expectedValues = @($Expected)
	if ($actualValues.Count -ne $expectedValues.Count) {
		return $false
	}
	for ($i = 0; $i -lt $actualValues.Count; $i++) {
		if (([string]$actualValues[$i]) -cne ([string]$expectedValues[$i])) {
			return $false
		}
	}
	return $true
}

function Get-PendingTweaks($Plan) {
	foreach ($tweak in $Plan) {
		try {
			$previous = Read-Tweak $tweak
			if (Test-TweakState $tweak $previous $tweak.Target Apply) {
				continue
			}
			Add-Member -InputObject $tweak -NotePropertyName Previous -NotePropertyValue $previous
			if ($tweak.Kind -eq 'Registry') {
				Add-Member -InputObject $tweak -NotePropertyName MissingKeys -NotePropertyValue @(Get-MissingRegistryKeys $tweak)
			}
			$tweak
		}
		catch {
			throw "Could not capture $($tweak.Label). No settings were changed. $($_.Exception.Message)"
		}
	}
}

function Invoke-TweakChanges($Changes, [ValidateSet('Apply', 'Restore')][string]$Action) {
	$failedCount = 0
	foreach ($tweak in $Changes) {
		$expected = $tweak.Target
		if ($Action -eq 'Restore') {
			$expected = $tweak.Previous
		}
		try {
			$actual = Read-Tweak $tweak
			if (-not (Test-TweakState $tweak $actual $expected $Action)) {
				if ($tweak.Kind -eq 'Registry') {
					Write-RegistryTweak $tweak $expected
				}
				else {
					Write-NetworkTweak $tweak $expected $Action
				}
				$actual = Read-Tweak $tweak
				if (-not (Test-TweakState $tweak $actual $expected $Action)) {
					throw 'Windows did not report the expected value after the write.'
				}
			}
			if ($Action -eq 'Restore' -and $tweak.Kind -eq 'Registry') {
				Remove-EmptyBackupKeys $tweak
			}
			if ($Action -eq 'Restore' -and $tweak.Kind -eq 'TcpGlobal' -and
				-not (Test-TweakState $null $actual.Active $expected.Active Apply)) {
				Write-Warning 'Saved TCP configuration was restored. Windows does not expose a separate setter for the temporary active TCP settings.'
			}
			Write-Host "[OK] $($tweak.Label)" -ForegroundColor Green
		}
		catch {
			$failedCount++
			Write-Host "[FAILED] $($tweak.Label): $($_.Exception.Message)" -ForegroundColor Red
		}
	}
	if ($failedCount) {
		throw "$failedCount setting(s) failed. The backup remains available for restore."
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

function Read-Choice([string[]]$Keys) {
	do {
		$key = [string][Console]::ReadKey($true).KeyChar
	} until ($key -in $Keys)
	Write-Host $key
	return $key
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

function Get-ScriptFolder {
	Split-Path -LiteralPath $env:SIMPLE_OPTIMIZER_ENTRY
}

function Test-StartedFromZip {
	$entry = $env:SIMPLE_OPTIMIZER_ENTRY
	$entry -match '\\AppData\\Local\\Temp\\' -or $entry.StartsWith($env:TEMP, [StringComparison]::OrdinalIgnoreCase)
}

function Get-PowerPlanName([string]$CpuName) {
	if ($CpuName -match 'Ryzen 9 \w*X3D') {
		'AMD Ryzen 9 x3D V2'
	}
	elseif ($CpuName -match 'Ryzen') {
		'AMD Ryzen'
	}
	else {
		'Ultimate Performance'
	}
}

function Get-Hardware {
	$system = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
	$chassis = @(Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction SilentlyContinue | ForEach-Object { $_.ChassisTypes })
	$cpu = [string](Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1).Name
	$gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name })
	$nvidia = $gpus | Where-Object PNPDeviceID -Match 'VEN_10DE' | Select-Object -First 1
	$gpu = if ($nvidia) { $nvidia } else { $gpus | Select-Object -First 1 }

	$shortCpu = ($cpu -replace '\((R|TM)\)' -replace '\s+(\d+-Core Processor|w/|(CPU\s+)?@).*$').Trim()
	[pscustomobject]@{
		# Not decided by the battery, because a UPS also shows up as one.
		IsLaptop = $system.PCSystemType -eq 2 -or @($chassis | Where-Object { $_ -in 8, 9, 10, 11, 14, 30, 31, 32 }).Count -gt 0
		CpuName = if ($shortCpu) { $shortCpu } else { 'Unknown CPU' }
		PowerPlan = Get-PowerPlanName $cpu
		HasNvidia = $null -ne $nvidia
		GpuName = if ($gpu) { $gpu.Name } else { 'Unknown GPU' }
		HasNvme = @(Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object BusType -EQ 'NVMe').Count -gt 0
		IsDomainJoined = [bool]$system.PartOfDomain
	}
}

function Get-AutoPlan($Hardware, [switch]$All) {
	$battery = if ($Hardware.IsLaptop -and -not $All) { 'Ask' } else { 'Run' }
	$caution = if ($All) { 'Run' } else { 'Skip' }
	$modes = [ordered]@{
		RestorePoint = 'Run'
		PowerPlan = $battery
		Performance = 'Run'
		Game = 'Run'
		System = 'Run'
		WindowsSettings = 'Run'
		Nvme = if ($Hardware.HasNvme) { 'Run' } else { 'Skip' }
		Networking = 'Run'
		DeviceManager = $battery
		BitLocker = 'Run'
		WebView2 = $caution
		Msi = 'Run'
		MemoryCompression = 'Run'
		P0State = if ($Hardware.HasNvidia) { $battery } else { 'Skip' }
		NetworkAdapter = $battery
		Ctt = 'Run'
		Hibernation = $battery
		Services = 'Run'
		CrossDeviceResume = $caution
		NetworkServices = $caution
		ManufacturerServices = 'Run'
		OneDrive = if ($All) { 'Run' } else { 'Ask' }
		Edge = 'Ask'
		NvidiaGuide = if ($Hardware.HasNvidia) { 'Ask' } else { 'Skip' }
		Cleanup = 'Run'
	}
	foreach ($id in $modes.Keys) {
		[pscustomobject]@{ Id = $id; Mode = $modes[$id] }
	}
}

$results = [Collections.Generic.List[object]]::new()

function Add-Result([string]$Area, [string]$Status, [string]$Reason) {
	$results.Add([pscustomobject]@{ Area = $Area; Status = $Status; Reason = $Reason })
}

function Get-GamePlan {
	New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games' 'GPU Priority' DWord 8
	New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games' 'Priority' DWord 6
	New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games' 'Scheduling Category' String 'High'
	New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games' 'SFIO Priority' String 'High'
}

function Get-SystemPlan {
	New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'NetworkThrottlingIndex' DWord 4294967295
	New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'SystemResponsiveness' DWord 10
	New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' DWord 38
	New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' 'StartupDelayInMSec' DWord 1
	New-RegistryTweak 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' 'WaitForIdleState' DWord 0
}

function Get-WindowsPlan([switch]$Manual) {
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

function Get-NvmePlan {
	New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Policies\Microsoft\FeatureManagement\Overrides' '3244671118' DWord 1
	New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Policies\Microsoft\FeatureManagement\Overrides' '1853569164' DWord 1
	New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Policies\Microsoft\FeatureManagement\Overrides' '156965516' DWord 1
	New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Policies\Microsoft\FeatureManagement\Overrides' '735209102' DWord 1
}

function Get-NetworkingPlan([switch]$Manual, [switch]$SkipAdapterPower) {
	$adapters = @(Get-NetAdapter -Physical | Where-Object { $_.ifIndex -gt 0 -and $_.InterfaceGuid })
	if ($adapters.Count -eq 0) {
		Write-Warning 'No physical network adapters were found.'
	}
	Write-Host 'The 100 Mbps slider is an SG TCP Optimizer input. The adapter link speed is unchanged.'
	Write-Host 'Legacy Windows Scaling Heuristics and TCP Chimney have no effective setting on current Windows 11.'
	if (-not $Manual -or (Confirm-TweakGroup 'Optimize global TCP settings (RSS, auto-tuning, ECN, timestamps, RSC, retries)')) {
		$values = @($tcpGlobalTarget.Values)
		[pscustomobject]@{
			Kind = 'TcpGlobal'
			Label = 'TCP global (auto-tuning, RSS, ECN, timestamps, initial RTO, RSC, Non-SACK, SYN retries)'
			Names = @($tcpGlobalTarget.Keys)
			Target = [pscustomobject]@{ Active = $values; Persistent = $values }
		}
	}
	if (-not $Manual -or (Confirm-TweakGroup 'Use CTCP congestion control and a 300 ms minimum retransmission timeout')) {
		[pscustomobject]@{ Kind = 'TcpInternet'; Label = 'Internet TCP template (CTCP, minimum RTO)'; Target = @('ctcp', '300') }
	}
	if (-not $Manual -or (Confirm-TweakGroup 'Set the default TTL / hop limit to 64')) {
		foreach ($family in 'IPv4', 'IPv6') {
			[pscustomobject]@{ Kind = 'HopLimit'; Label = "$family default TTL / hop limit"; Family = $family; Target = 64 }
		}
	}

	if (-not $Manual -or (Confirm-TweakGroup 'Allow 10 connections per server in Explorer and Internet Explorer')) {
		$featureControl = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Internet Explorer\MAIN\FeatureControl'
		foreach ($feature in 'FEATURE_MAXCONNECTIONSPER1_0SERVER', 'FEATURE_MAXCONNECTIONSPERSERVER') {
			foreach ($program in 'explorer.exe', 'iexplore.exe') {
				New-RegistryTweak "$featureControl\$feature" $program DWord 10
			}
		}
	}
	$tcpip = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip'
	if (-not $Manual -or (Confirm-TweakGroup 'Prioritize local, hosts file and DNS name resolution')) {
		New-RegistryTweak "$tcpip\ServiceProvider" LocalPriority DWord 4
		New-RegistryTweak "$tcpip\ServiceProvider" HostsPriority DWord 5
		New-RegistryTweak "$tcpip\ServiceProvider" DnsPriority DWord 6
		New-RegistryTweak "$tcpip\ServiceProvider" NetbtPriority DWord 7
	}
	if (-not $Manual -or (Confirm-TweakGroup 'Allow more ports and release closed connections faster')) {
		New-RegistryTweak "$tcpip\Parameters" MaxUserPort DWord 65534
		New-RegistryTweak "$tcpip\Parameters" TcpTimedWaitDelay DWord 30
	}
	if (-not $Manual -or (Confirm-TweakGroup 'Remove the QoS bandwidth reservation')) {
		New-RegistryTweak "$tcpip\QoS" 'Do not use NLA' String '1'
		New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\Psched' NonBestEffortLimit DWord 0
	}
	if (-not $Manual -or (Confirm-TweakGroup 'Minimize memory used for file sharing')) {
		New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' LargeSystemCache DWord 0
		New-RegistryTweak 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' Size DWord 1
	}
	$disableNagle = -not $Manual -or (Confirm-TweakGroup "Turn off Nagle's algorithm and delayed ACKs")
	if ($disableNagle -and (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\MSMQ\Parameters')) {
		New-RegistryTweak 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\MSMQ\Parameters' TCPNoDelay DWord 1
	}

	$offloadValues = [ordered]@{
		'*RSS' = '1'
		'*RscIPv4' = '0'
		'*RscIPv6' = '0'
		'*IPChecksumOffloadIPv4' = '3'
		'*TCPChecksumOffloadIPv4' = '3'
		'*TCPChecksumOffloadIPv6' = '3'
		'*UDPChecksumOffloadIPv4' = '3'
		'*UDPChecksumOffloadIPv6' = '3'
		'*TCPUDPChecksumOffloadIPv4' = '3'
		'*TCPUDPChecksumOffloadIPv6' = '3'
		'*LsoV1IPv4' = '1'
		'*LsoV2IPv4' = '1'
		'*LsoV2IPv6' = '1'
	}
	if ($adapters.Count -eq 0) {
		return
	}
	$setOffloads = -not $Manual -or (Confirm-TweakGroup 'Optimize adapter offloads (RSS, checksum and LSO on, RSC off)')
	$setMtu = -not $Manual -or (Confirm-TweakGroup 'Set the MTU to 1500')
	$setPower = -not $SkipAdapterPower -and (-not $Manual -or (Confirm-TweakGroup 'Stop Windows from turning off the network adapter'))
	foreach ($adapter in $adapters) {
		$guid = ([guid]$adapter.InterfaceGuid).ToString('B')
		$adapterName = [WildcardPattern]::Escape($adapter.Name)
		if ($setOffloads) {
			Get-AdapterPropertyTweaks $adapter $offloadValues
		}
		foreach ($family in $(if ($setMtu) { 'IPv4', 'IPv6' })) {
			$binding = if ($family -eq 'IPv4') { 'ms_tcpip' } else { 'ms_tcpip6' }
			if (-not (Get-NetAdapterBinding -Name $adapterName -ComponentID $binding -IncludeHidden).Enabled) {
				continue
			}
			[pscustomobject]@{
				Kind = 'Mtu'
				Label = "$($adapter.Name): $family MTU"
				AdapterGuid = $guid
				Family = $family
				Target = @(1500, 1500)
			}
		}
		$interfaceKey = "$tcpip\Parameters\Interfaces\$guid"
		if ($disableNagle -and (Test-Path -LiteralPath ('Registry::' + $interfaceKey))) {
			New-RegistryTweak $interfaceKey TcpAckFrequency DWord 1
			New-RegistryTweak $interfaceKey TCPNoDelay DWord 1
			New-RegistryTweak $interfaceKey TcpDelAckTicks DWord 0
		}
	}
	if ($setPower) {
		Get-AdapterPowerTweaks $adapters
	}
}

function Get-AdapterPlan {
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

$flags = 0x03
$desktop = 'HKCU:\Control Panel\Desktop'
$windowMetrics = 'HKCU:\Control Panel\Desktop\WindowMetrics'
$advanced = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
$dwm = 'HKCU:\Software\Microsoft\Windows\DWM'
$visualEffects = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'

function ToInt($Value) {
	if ([bool]$Value) { return 1 }
	return 0
}

function Set-DwordValue([string]$Path, [string]$Name, [int]$Value) {
	if (-not (Test-Path -Path $Path)) {
		New-Item -Path $Path -Force | Out-Null
	}
	New-ItemProperty -Path $Path -Name $Name -PropertyType DWord -Value $Value -Force | Out-Null
}

function Set-StringValue([string]$Path, [string]$Name, [string]$Value) {
	if (-not (Test-Path -Path $Path)) {
		New-Item -Path $Path -Force | Out-Null
	}
	New-ItemProperty -Path $Path -Name $Name -PropertyType String -Value $Value -Force | Out-Null
}

$presets = [ordered]@{
	'1' = @{
		Name = 'Default'
		AnimateControls = $true
		AnimateWindows = $true
		TaskbarAnimations = $true
		Peek = $true
		MenuAnimation = $true
		TooltipAnimation = $true
		SelectionFade = $true
		SaveTaskbarThumbnails = $false
		CursorShadow = $false
		WindowShadow = $true
		ShowThumbnails = $true
		TranslucentSelection = $true
		DragFullWindows = $true
		ComboBoxAnimation = $true
		FontSmoothing = $true
		ListBoxSmoothScrolling = $true
		IconLabelShadow = $true
	}
	'2' = @{
		Name = 'Balanced'
		AnimateControls = $true
		AnimateWindows = $true
		TaskbarAnimations = $true
		Peek = $false
		MenuAnimation = $true
		TooltipAnimation = $true
		SelectionFade = $true
		SaveTaskbarThumbnails = $false
		CursorShadow = $false
		WindowShadow = $false
		ShowThumbnails = $true
		TranslucentSelection = $false
		DragFullWindows = $true
		ComboBoxAnimation = $true
		FontSmoothing = $true
		ListBoxSmoothScrolling = $true
		IconLabelShadow = $true
	}
	'3' = @{
		Name = 'Optimized'
		AnimateControls = $false
		AnimateWindows = $false
		TaskbarAnimations = $true
		Peek = $false
		MenuAnimation = $false
		TooltipAnimation = $false
		SelectionFade = $false
		SaveTaskbarThumbnails = $true
		CursorShadow = $false
		WindowShadow = $false
		ShowThumbnails = $true
		TranslucentSelection = $false
		DragFullWindows = $true
		ComboBoxAnimation = $false
		FontSmoothing = $true
		ListBoxSmoothScrolling = $false
		IconLabelShadow = $false
	}
}

$script:csharpCompiled = $false

function Apply-Preset([hashtable]$Preset) {
	if (-not $script:csharpCompiled) {
		Write-Host "Initializing native libraries (this might take a second)..." -ForegroundColor Yellow
		$signature = @'
using System;
using System.Runtime.InteropServices;

public static class VisualEffectsNative
{
	[StructLayout(LayoutKind.Sequential)]
	public struct ANIMATIONINFO
	{
		public uint cbSize;
		public int iMinAnimate;
	}

	[DllImport("user32.dll", SetLastError = true)]
	private static extern bool SystemParametersInfo(uint uiAction, uint uiParam, IntPtr pvParam, uint fWinIni);

	[DllImport("user32.dll", SetLastError = true, EntryPoint = "SystemParametersInfo")]
	private static extern bool SystemParametersInfoAnimation(uint uiAction, uint uiParam, ref ANIMATIONINFO pvParam, uint fWinIni);

	public static bool SetBoolParam(uint action, bool enabled, uint flags)
	{
		return SystemParametersInfo(action, 0, enabled ? new IntPtr(1) : IntPtr.Zero, flags);
	}

	public static bool SetUIntParam(uint action, bool enabled, uint flags)
	{
		return SystemParametersInfo(action, enabled ? 1u : 0u, IntPtr.Zero, flags);
	}

	public static bool SetAnimation(bool enabled, uint flags)
	{
		ANIMATIONINFO info = new ANIMATIONINFO();
		info.cbSize = (uint)Marshal.SizeOf(typeof(ANIMATIONINFO));
		info.iMinAnimate = enabled ? 1 : 0;
		return SystemParametersInfoAnimation(0x0049, info.cbSize, ref info, flags);
	}
}
'@
		Add-Type $signature
		$script:csharpCompiled = $true
	}

	Set-DwordValue $visualEffects 'VisualFXSetting' 3

	[VisualEffectsNative]::SetBoolParam(0x1043, [bool]$Preset['AnimateControls'], $flags) | Out-Null
	[VisualEffectsNative]::SetAnimation([bool]$Preset['AnimateWindows'], $flags) | Out-Null
	Set-StringValue $windowMetrics 'MinAnimate' "$(ToInt ([bool]$Preset['AnimateWindows']))"

	Set-DwordValue $advanced 'TaskbarAnimations' (ToInt $Preset['TaskbarAnimations'])
	Set-DwordValue $dwm 'EnableAeroPeek' (ToInt $Preset['Peek'])
	Set-DwordValue $advanced 'DisablePreviewDesktop' $(if ([bool]$Preset['Peek']) { 0 } else { 1 })

	[VisualEffectsNative]::SetBoolParam(0x1003, [bool]$Preset['MenuAnimation'], $flags) | Out-Null
	[VisualEffectsNative]::SetBoolParam(0x1013, [bool]$Preset['MenuAnimation'], $flags) | Out-Null
	[VisualEffectsNative]::SetBoolParam(0x1017, [bool]$Preset['TooltipAnimation'], $flags) | Out-Null
	[VisualEffectsNative]::SetBoolParam(0x1019, [bool]$Preset['TooltipAnimation'], $flags) | Out-Null
	[VisualEffectsNative]::SetBoolParam(0x1015, [bool]$Preset['SelectionFade'], $flags) | Out-Null

	Set-DwordValue $dwm 'AlwaysHibernateThumbnails' (ToInt $Preset['SaveTaskbarThumbnails'])
	[VisualEffectsNative]::SetBoolParam(0x101B, [bool]$Preset['CursorShadow'], $flags) | Out-Null
	[VisualEffectsNative]::SetBoolParam(0x1025, [bool]$Preset['WindowShadow'], $flags) | Out-Null
	Set-DwordValue $dwm 'EnableWindowShadow' (ToInt $Preset['WindowShadow'])

	$iconsOnly = 1
	if ([bool]$Preset['ShowThumbnails']) { $iconsOnly = 0 }
	Set-DwordValue $advanced 'IconsOnly' $iconsOnly
	Set-DwordValue $advanced 'ListviewAlphaSelect' (ToInt $Preset['TranslucentSelection'])

	[VisualEffectsNative]::SetUIntParam(0x0025, [bool]$Preset['DragFullWindows'], $flags) | Out-Null
	Set-StringValue $desktop 'DragFullWindows' "$(ToInt ([bool]$Preset['DragFullWindows']))"

	[VisualEffectsNative]::SetBoolParam(0x1005, [bool]$Preset['ComboBoxAnimation'], $flags) | Out-Null
	[VisualEffectsNative]::SetUIntParam(0x004B, [bool]$Preset['FontSmoothing'], $flags) | Out-Null
	$fontSmoothingValue = if ([bool]$Preset['FontSmoothing']) { 2 } else { 0 }
	Set-StringValue $desktop 'FontSmoothing' "$fontSmoothingValue"
	Set-DwordValue $desktop 'FontSmoothingType' $fontSmoothingValue

	[VisualEffectsNative]::SetBoolParam(0x1007, [bool]$Preset['ListBoxSmoothScrolling'], $flags) | Out-Null
	Set-DwordValue $advanced 'ListviewShadow' (ToInt $Preset['IconLabelShadow'])
}

$deviceTypes = @("ACPI", "HID", "PCI", "USB")
$infText = @{}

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
function Get-DriverDefaults([string]$InstanceId, [string[]]$Names) {
	$defaults = @{}
	$valuePattern = '^HKR\s*,\s*"?([^",]*)"?\s*,\s*"?(' + ($Names -join '|') + ')"?\s*,\s*([^,]*),\s*"?([^"]+)"?$'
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
			elseif ($line -match $valuePattern) {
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
		$defaults = Get-DriverDefaults ($Key.Name -replace '^.*?\\Enum\\(.+)\\Device Parameters.*$', '$1') $Names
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
			$value = if ($Default) { (Get-DriverDefaults $gpu.InstanceId MSISupported)["$msiKey\MSISupported"].Value } else { 1 }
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

$script:HasErrors = $false

$webView2Guid = '{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}'
$installPolicy = "Install$webView2Guid"
$updatePolicy = "Update$webView2Guid"
$policyRoots = @(
	'HKLM:\SOFTWARE\Policies\Microsoft\EdgeUpdate'
	'HKCU:\SOFTWARE\Policies\Microsoft\EdgeUpdate'
)

$systemRoot = Join-Path -Path $env:SystemRoot -ChildPath 'System32'
$takeOwnTool = Join-Path -Path $systemRoot -ChildPath 'takeown.exe'
$icaclsTool = Join-Path -Path $systemRoot -ChildPath 'icacls.exe'
$attribTool = Join-Path -Path $systemRoot -ChildPath 'attrib.exe'
$choiceTool = Join-Path -Path $systemRoot -ChildPath 'choice.exe'

function Invoke-NativeTool {
	param(
		[Parameter(Mandatory = $true)]
		[string]$FilePath,

		[Parameter(Mandatory = $true)]
		[string[]]$Arguments,

		[Parameter(Mandatory = $true)]
		[string]$ErrorMessage
	)

	$null = & $FilePath @Arguments 2>&1
	if ($LASTEXITCODE -ne 0) {
		Write-Host "  $ErrorMessage" -ForegroundColor Red
		$script:HasErrors = $true
		return $false
	}

	return $true
}

function Set-FolderWritable {
	param(
		[Parameter(Mandatory = $true)]
		[string]$Path
	)

	if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
		return $true
	}

	Invoke-NativeTool -FilePath $attribTool -Arguments @('-R', $Path, '/S', '/D') -ErrorMessage "Could not remove read-only protection from '$Path'."
}

function Set-FolderReadOnly {
	param(
		[Parameter(Mandatory = $true)]
		[string]$Path
	)

	if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
		return $true
	}

	Invoke-NativeTool -FilePath $attribTool -Arguments @('+R', $Path, '/S', '/D') -ErrorMessage "Could not set read-only protection on '$Path'."
}

# takeown expects the "yes" letter of the Windows language (J in German), choice prints it as [J,N]?
function Get-YesLetter {
	if ("$(cmd.exe /d /c "$choiceTool <nul 2>nul")" -match '^\[(\w)') {
		return $Matches[1]
	}
	return 'Y'
}

function Set-WebViewFolderPermissions {
	param(
		[Parameter(Mandatory = $true)]
		[string]$Path
	)

	if (-not (Set-FolderWritable -Path $Path)) {
		return $false
	}

	$takeOwnOk = Invoke-NativeTool `
		-FilePath $takeOwnTool `
		-Arguments @('/F', $Path, '/R', '/D', (Get-YesLetter)) `
		-ErrorMessage "Could not take ownership of '$Path'."

	$inheritanceOk = Invoke-NativeTool `
		-FilePath $icaclsTool `
		-Arguments @($Path, '/inheritance:r', '/T', '/C', '/Q') `
		-ErrorMessage "Could not remove inherited permissions from '$Path'."

	# S-1-5-32-544 is the language-independent SID of the local Administrators group.
	$adminAccessOk = Invoke-NativeTool `
		-FilePath $icaclsTool `
		-Arguments @($Path, '/grant', '*S-1-5-32-544:(OI)(CI)F', '/T', '/C', '/Q') `
		-ErrorMessage "Could not grant full control to Administrators on '$Path'."

	return ($takeOwnOk -and $inheritanceOk -and $adminAccessOk)
}

function Reset-WebViewFolderPermissions {
	param(
		[Parameter(Mandatory = $true)]
		[string]$Path
	)

	if (-not (Set-FolderWritable -Path $Path)) {
		return $false
	}

	Invoke-NativeTool -FilePath $icaclsTool -Arguments @($Path, '/reset', '/T', '/C', '/Q') -ErrorMessage "Could not restore default permissions on '$Path'."
}

function Set-PolicyDword {
	param(
		[Parameter(Mandatory = $true)]
		[string]$Path,

		[Parameter(Mandatory = $true)]
		[string]$Name,

		[Parameter(Mandatory = $true)]
		[int]$Value
	)

	try {
		if (-not (Test-Path -LiteralPath $Path)) {
			New-Item -Path $Path -Force -ErrorAction Stop | Out-Null
		}

		New-ItemProperty -Path $Path -Name $Name -PropertyType DWord -Value $Value -Force -ErrorAction Stop | Out-Null
		$currentValue = (Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop).$Name
		if ([int]$currentValue -ne $Value) {
			throw 'The policy value could not be verified.'
		}

		return $true
	}
	catch {
		Write-Host "  Failed to set policy '$Name'." -ForegroundColor Red
		$script:HasErrors = $true
		return $false
	}
}

function Remove-PolicyValue {
	param(
		[Parameter(Mandatory = $true)]
		[string]$Path,

		[Parameter(Mandatory = $true)]
		[string]$Name
	)

	try {
		if (-not (Test-Path -LiteralPath $Path)) {
			return $true
		}

		$properties = Get-ItemProperty -Path $Path -ErrorAction Stop
		if ($null -eq $properties.PSObject.Properties[$Name]) {
			return $true
		}

		Remove-ItemProperty -Path $Path -Name $Name -Force -ErrorAction Stop
		return $true
	}
	catch {
		Write-Host "  Failed to remove policy '$Name'." -ForegroundColor Red
		$script:HasErrors = $true
		return $false
	}
}

function Get-WebViewProcesses {
	# msedge is intentionally excluded because it is the normal Edge browser.
	foreach ($name in @('msedgewebview2', 'MicrosoftEdgeUpdate', 'MicrosoftEdgeUpdateBroker', 'MicrosoftEdgeUpdateCore')) {
		@(Get-Process -Name $name -ErrorAction SilentlyContinue)
	}
}

function Stop-WebViewProcesses {
	$running = @(Get-WebViewProcesses)
	if ($running.Count -eq 0) {
		return $true
	}

	Write-Host 'Stopping WebView2 and update processes...' -ForegroundColor Cyan
	foreach ($process in @($running | Sort-Object -Property Id -Unique)) {
		try {
			Stop-Process -Id $process.Id -Force -ErrorAction Stop
		}
		catch {
			Write-Host "  Could not stop '$($process.ProcessName)' (PID $($process.Id))." -ForegroundColor Yellow
		}
	}

	$deadline = (Get-Date).AddSeconds(2)
	do {
		if (@(Get-WebViewProcesses).Count -eq 0) {
			return $true
		}

		Start-Sleep -Milliseconds 100
	}
	while ((Get-Date) -lt $deadline)

	Write-Host '  At least one WebView2 or update process is still running.' -ForegroundColor Yellow
	return $false
}

function Stop-EdgeUpdateServices {
	foreach ($name in @('edgeupdate', 'edgeupdatem')) {
		$service = Get-Service -Name $name -ErrorAction SilentlyContinue
		if ($null -eq $service -or $service.Status -eq 'Stopped') {
			continue
		}

		try {
			Stop-Service -InputObject $service -Force -ErrorAction Stop
		}
		catch {
			Write-Host "  Could not stop service '$name'." -ForegroundColor Yellow
		}
	}
}

function Get-WebViewInstallations {
	$installations = @()
	$roots = @(${env:ProgramFiles(x86)}, $env:ProgramFiles, $env:ProgramW6432, $env:LOCALAPPDATA)
	$seenPaths = @{}

	foreach ($root in $roots) {
		if ([string]::IsNullOrWhiteSpace($root)) {
			continue
		}

		$webViewPath = Join-Path -Path $root -ChildPath 'Microsoft\EdgeWebView'
		if ($seenPaths.ContainsKey($webViewPath)) {
			continue
		}

		$seenPaths[$webViewPath] = $true
		$installations += [PSCustomObject]@{
			WebViewPath     = $webViewPath
			ApplicationPath = Join-Path -Path $webViewPath -ChildPath 'Application'
		}
	}

	return $installations
}

function Get-ApplicationBackupFolders {
	param(
		[Parameter(Mandatory = $true)]
		[string]$WebViewPath
	)

	@(
		Get-ChildItem -LiteralPath $WebViewPath -Directory -Force -ErrorAction SilentlyContinue |
		Where-Object { $_.Name -match '^Application\.old(\.\d+)?$' }
	)
}

function Get-ApplicationBackupPath {
	param(
		[Parameter(Mandatory = $true)]
		[string]$WebViewPath
	)

	$originalPath = Join-Path -Path $WebViewPath -ChildPath 'Application.old'
	if (-not (Test-Path -LiteralPath $originalPath)) {
		return $originalPath
	}

	for ($index = 1; $index -le 99; $index++) {
		$candidate = Join-Path -Path $WebViewPath -ChildPath "Application.old.$index"
		if (-not (Test-Path -LiteralPath $candidate)) {
			return $candidate
		}
	}

	return $null
}

function Disable-WebViewApplication {
	param(
		[Parameter(Mandatory = $true)]
		[string]$WebViewPath,

		[Parameter(Mandatory = $true)]
		[string]$ApplicationPath
	)

	if (-not (Test-Path -LiteralPath $ApplicationPath -PathType Container)) {
		$backup = Get-ApplicationBackupFolders -WebViewPath $WebViewPath | Select-Object -First 1
		if ($null -ne $backup) {
			Write-Host "  Application is already disabled as '$($backup.Name)'." -ForegroundColor DarkCyan
		}
		return $true
	}

	$destinationPath = Get-ApplicationBackupPath -WebViewPath $WebViewPath
	if ([string]::IsNullOrWhiteSpace($destinationPath)) {
		Write-Host '  No free Application.old name is available.' -ForegroundColor Red
		$script:HasErrors = $true
		return $false
	}

	$delays = @(0, 150, 250, 400, 600, 800, 1000)
	for ($attempt = 0; $attempt -lt $delays.Count; $attempt++) {
		if ($delays[$attempt] -gt 0) {
			Start-Sleep -Milliseconds $delays[$attempt]
		}

		Stop-EdgeUpdateServices
		Stop-WebViewProcesses | Out-Null

		try {
			Move-Item -LiteralPath $ApplicationPath -Destination $destinationPath -ErrorAction Stop
			if (-not (Test-Path -LiteralPath $ApplicationPath)) {
				Write-Host "  Application renamed to '$(Split-Path -Path $destinationPath -Leaf)'." -ForegroundColor Green
				return $true
			}
		}
		catch {
			if ($attempt -eq 0) {
				Write-Host '  Application is locked. Retrying briefly...' -ForegroundColor Yellow
			}
		}
	}

	Write-Host "  Could not rename '$ApplicationPath'." -ForegroundColor Red
	$script:HasErrors = $true
	return $false
}

function Restore-WebViewApplication {
	param(
		[Parameter(Mandatory = $true)]
		[string]$WebViewPath,

		[Parameter(Mandatory = $true)]
		[string]$ApplicationPath
	)

	if (Test-Path -LiteralPath $ApplicationPath -PathType Container) {
		Write-Host '  Application is already present.' -ForegroundColor DarkCyan
		return $true
	}

	$backupFolders = @(Get-ApplicationBackupFolders -WebViewPath $WebViewPath)
	if ($backupFolders.Count -eq 0) {
		return $true
	}

	$sourceFolder = $backupFolders | Where-Object { $_.Name -eq 'Application.old' } | Select-Object -First 1
	if ($null -eq $sourceFolder) {
		$sourceFolder = $backupFolders | Sort-Object Name | Select-Object -First 1
	}

	try {
		Move-Item -LiteralPath $sourceFolder.FullName -Destination $ApplicationPath -ErrorAction Stop
		Write-Host "  Application restored from '$($sourceFolder.Name)'." -ForegroundColor Green
		return $true
	}
	catch {
		Write-Host "  Could not restore '$($sourceFolder.Name)'." -ForegroundColor Red
		$script:HasErrors = $true
		return $false
	}
}

function Disable-WebView2 {
	$script:HasErrors = $false

	Write-Host 'Microsoft Edge WebView2 Runtime: Off...' -ForegroundColor Cyan
	Write-Host ''
	Write-Host 'Disabling WebView2 installation and update policies...' -ForegroundColor Cyan

	foreach ($policyRoot in $policyRoots) {
		Set-PolicyDword -Path $policyRoot -Name $installPolicy -Value 0 | Out-Null
		Set-PolicyDword -Path $policyRoot -Name $updatePolicy -Value 0 | Out-Null
	}

	Write-Host 'Stopping Edge Update services and WebView2 processes...' -ForegroundColor Cyan
	Stop-EdgeUpdateServices
	Stop-WebViewProcesses | Out-Null

	$foundFolder = $false
	foreach ($installation in (Get-WebViewInstallations)) {
		if (-not (Test-Path -LiteralPath $installation.WebViewPath -PathType Container)) {
			continue
		}

		$foundFolder = $true
		Write-Host "Claiming '$($installation.WebViewPath)'..." -ForegroundColor Cyan
		$permissionsSet = Set-WebViewFolderPermissions -Path $installation.WebViewPath

		if ($permissionsSet) {
			Disable-WebViewApplication `
				-WebViewPath $installation.WebViewPath `
				-ApplicationPath $installation.ApplicationPath | Out-Null

			Write-Host "Making '$($installation.WebViewPath)' read-only..." -ForegroundColor Cyan
			Set-FolderReadOnly -Path $installation.WebViewPath | Out-Null
		}
	}

	if (-not $foundFolder) {
		Write-Host 'No EdgeWebView folder was found in the known locations.' -ForegroundColor Yellow
	}

	if (-not $script:HasErrors) {
		Write-Host "`nWebView2 Runtime is now disabled!" -ForegroundColor Green
	}
	else {
		Write-Host "`nWebView2 Runtime could not be fully disabled." -ForegroundColor Red
	}
}

function Restore-WebView2 {
	$script:HasErrors = $false

	Write-Host 'Microsoft Edge WebView2 Runtime: Default...' -ForegroundColor Cyan
	Write-Host ''
	Stop-WebViewProcesses | Out-Null

	foreach ($installation in (Get-WebViewInstallations)) {
		if (-not (Test-Path -LiteralPath $installation.WebViewPath -PathType Container)) {
			continue
		}

		Write-Host "Restoring ownership and read-only protection from '$($installation.WebViewPath)'..." -ForegroundColor Cyan
		Set-FolderWritable -Path $installation.WebViewPath | Out-Null
		Restore-WebViewApplication `
			-WebViewPath $installation.WebViewPath `
			-ApplicationPath $installation.ApplicationPath | Out-Null
		Reset-WebViewFolderPermissions -Path $installation.WebViewPath | Out-Null
	}

	Write-Host 'Restoring WebView2 installation and update policies...' -ForegroundColor Cyan
	foreach ($policyRoot in $policyRoots) {
		Remove-PolicyValue -Path $policyRoot -Name $installPolicy | Out-Null
		Remove-PolicyValue -Path $policyRoot -Name $updatePolicy | Out-Null
	}

	if (-not $script:HasErrors) {
		Write-Host "`nWebView2 Runtime is now set to default!" -ForegroundColor Green
	}
	else {
		Write-Host "`nWebView2 Runtime could not be fully restored." -ForegroundColor Red
	}
}

function New-Option([string]$Text, [scriptblock]$Action) {
	[pscustomobject]@{ Text = $Text; Action = $Action }
}

function New-Preview([string]$Summary, [string[]]$Details) {
	[pscustomobject]@{ Summary = $Summary; Details = $Details }
}

function Skip-Area([string]$Reason) {
	throw [OperationCanceledException]::new($Reason)
}

function Format-TweakState($State) {
	if ($State -is [pscustomobject]) {
		if ($State.PSObject.Properties['Active']) {
			return $State.Active -join ', '
		}
		if (-not $State.Type) {
			return 'not set'
		}
		if ($State.Type -eq 'Binary') {
			return ($State.Value | ForEach-Object { $_.ToString('x2') }) -join ''
		}
		return $State.Value -join ', '
	}
	return $State -join ', '
}

# In Auto the battery tweaks are asked at the end on laptops.
function Test-AskBattery($Context) {
	$Context.Hardware.IsLaptop -and -not $Context.All
}

function Get-PlanPreview([object[]]$Plan) {
	if (-not $Plan) {
		return New-Preview 'no matching settings found'
	}
	$changes = @(Get-PendingTweaks $Plan)
	New-Preview "$($changes.Count) of $($Plan.Count) values" @($changes | ForEach-Object {
			"$($_.Label): $(Format-TweakState $_.Previous) -> $(Format-TweakState $_.Target)"
		})
}

# $tweakTitle is read by Save-Backup and Restore-Backup.
function Invoke-PlanArea([string]$Id, [object[]]$Plan) {
	$tweakTitle = $areas[$Id].Backup
	if (-not $Plan) {
		Skip-Area 'No matching settings were found or selected.'
	}
	$changes = @(Get-PendingTweaks $Plan)
	if ($changes.Count -eq 0) {
		Write-Host 'All supported settings already match.' -ForegroundColor Green
		return
	}
	$backupPath = Save-Backup (Join-Path (Get-ScriptFolder) "Backup\$tweakTitle") $changes
	Write-Host "Backup saved to $backupPath" -ForegroundColor Cyan
	Invoke-TweakChanges $changes -Action Apply
}

function Restore-PlanArea([string]$Id) {
	$tweakTitle = $areas[$Id].Backup
	Restore-Backup (Join-Path (Get-ScriptFolder) "Backup\$tweakTitle") (Get-ScriptFolder)
}

$powerPlans = @{
	'AMD Ryzen' = 'NMS Ryzen Optimized'
	'AMD Ryzen 9 x3D V2' = 'NMS Ryzen 9 x3D Optimized V2'
	'Ultimate Performance' = 'Ultimate Performance'
}
$balancedPlan = '381b4222-f694-41f0-9685-ff5bb260df2e'

function Get-PowerPlans {
	foreach ($line in powercfg.exe /list) {
		if ($line -match '([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})\s+\((.+)\)\s*(\*)?\s*$') {
			[pscustomobject]@{ Guid = $Matches[1]; Name = $Matches[2]; Active = [bool]$Matches[3] }
		}
	}
}

function Enable-PowerPlan([string]$Guid) {
	Invoke-Tool powercfg.exe @('/setactive', $Guid)
	if (-not (Get-PowerPlans | Where-Object { $_.Active -and $_.Guid -eq $Guid })) {
		throw 'Windows did not activate the power plan.'
	}
}

function Set-PowerPlan([string]$Name) {
	$existing = Get-PowerPlans | Where-Object Name -EQ $powerPlans[$Name] | Select-Object -First 1
	if ($existing) {
		Enable-PowerPlan $existing.Guid
		return
	}

	$guid = [guid]::NewGuid().ToString()
	if ($Name -eq 'Ultimate Performance') {
		Invoke-Tool powercfg.exe @('/duplicatescheme', 'e9a42b02-d5df-448d-aa00-03f14749eb61', $guid)
		Invoke-Tool powercfg.exe @('/changename', $guid, 'Ultimate Performance', 'Ultimate Performance powerplan ~ Made by NMS')
	}
	else {
		$file = Join-Path (Get-ScriptFolder) "$Name.pow"
		if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
			throw "$Name.pow is missing. It has to be in the same folder as this script."
		}
		Invoke-Tool powercfg.exe @('/import', $file, $guid)
	}
	Enable-PowerPlan $guid
}

function Set-DevicePower([switch]$Default) {
	$ErrorActionPreference = 'Continue'
	$failures = [ordered]@{}
	$script:processed = 0
	if ($Default) {
		Restore-DevicePowerSavingsDefault
	}
	else {
		Disable-DevicePowerSavings
	}
	foreach ($label in $failures.Keys) {
		Write-Host "[FAILED] ${label}: $($failures[$label])" -ForegroundColor Red
	}
	if ($failures.Count) {
		$first = @($failures.Keys)[0]
		throw "$($failures.Count) device setting(s) failed, for example ${first}: $($failures[$first])"
	}
	if ($script:processed -eq 0) {
		throw 'No device settings were found.'
	}
}

function Disable-AllBitLocker {
	$errors = @()
	$volumes = @(Get-BitLockerVolume -ErrorAction SilentlyContinue -ErrorVariable readErrors)
	foreach ($readError in $readErrors) {
		$errors += "Could not read a volume: $($readError.Exception.Message)"
	}
	foreach ($volume in $volumes) {
		if ($volume.ProtectionStatus -ne 'On' -and $volume.VolumeStatus -in 'FullyDecrypted', 'DecryptionInProgress') {
			continue
		}
		Write-Host "Disabling BitLocker on $($volume.MountPoint)..." -ForegroundColor Yellow
		try {
			Disable-BitLocker -MountPoint $volume.MountPoint | Out-Null
		}
		catch {
			$errors += "$($volume.MountPoint) $($_.Exception.Message)"
		}
	}
	if ($errors) {
		throw (($errors | Select-Object -Unique) -join ' ')
	}
}

function Get-BitLockerPreview {
	$drives = @(Get-BitLockerVolume | Where-Object { $_.ProtectionStatus -eq 'On' -or $_.VolumeStatus -notin 'FullyDecrypted', 'DecryptionInProgress' })
	if ($drives) {
		New-Preview "off ($($drives.MountPoint -join ', '))"
	}
	else {
		New-Preview 'already off'
	}
}

function Set-WebView2([switch]$Default) {
	$ErrorActionPreference = 'Continue'
	if ($Default) {
		Restore-WebView2
	}
	else {
		Disable-WebView2
	}
	if ($script:HasErrors) {
		throw 'Not every step worked, see the messages above.'
	}
}

function Invoke-DeviceScript([scriptblock]$Action) {
	$ErrorActionPreference = 'Continue'
	if ((& $Action) -ne 0) {
		throw 'Not every graphics card could be set, see the messages above.'
	}
}

function Set-MemoryCompression([bool]$Enabled) {
	if ($Enabled) {
		Enable-MMAgent -MemoryCompression | Out-Null
	}
	else {
		Disable-MMAgent -MemoryCompression | Out-Null
	}
	if ((Get-MMAgent).MemoryCompression -ne $Enabled) {
		throw 'Windows still reports the old setting. Restart your PC and check it again.'
	}
}

function New-ServiceTweak([string]$Name, [string]$Startup, [string]$Default) {
	[pscustomobject]@{ Name = $Name; Startup = $Startup; Default = $Default }
}

$serviceTweaks = @{
	Services = @(
		New-ServiceTweak Themes disabled auto
		New-ServiceTweak GameInputSvc disabled demand
		New-ServiceTweak DPS disabled auto
		New-ServiceTweak RmSvc demand demand
		New-ServiceTweak rdpbus disabled demand
		New-ServiceTweak SessionEnv disabled demand
		New-ServiceTweak Netlogon disabled demand
		New-ServiceTweak Spooler demand auto
		New-ServiceTweak edgeupdate demand delayed-auto
		New-ServiceTweak edgeupdatem demand demand
	)
	NetworkServices = @(
		New-ServiceTweak LanmanWorkstation demand auto
		New-ServiceTweak LanmanServer demand auto
		New-ServiceTweak DusmSvc demand auto
		New-ServiceTweak TrkWks demand auto
	)
	ManufacturerServices = @(
		New-ServiceTweak 'AMD Crash Defender Service' demand auto
		New-ServiceTweak 'AMD External Events Utility' demand auto
		New-ServiceTweak LGHUBUpdaterService demand auto
		New-ServiceTweak logi_lamparray_service demand auto
		New-ServiceTweak 'Razer Elevation Service' demand auto
		New-ServiceTweak 'Razer Game Manager Service 3' demand auto
	)
}
$startupNames = @{ 'auto' = 'Automatic'; 'delayed-auto' = 'Automatic (Delayed)'; 'demand' = 'Manual'; 'disabled' = 'Disabled' }

function Read-ServiceStartup($Service, [string]$Current) {
	$isDriver = (Get-Item -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$($Service.Name)").GetValue('Type') -eq 1
	Write-Host "[$($Service.Name)]  Current: $($startupNames[$Current]) | Recommended: $($startupNames[$Service.Startup]) | Default: $($startupNames[$Service.Default])"
	# Drivers do not support a delayed start.
	$keys = if ($isDriver) { '1', '3', '4', 'S' } else { '1', '2', '3', '4', 'S' }
	Write-Host "1. Automatic  $(if (-not $isDriver) { '2. Automatic (Delayed)  ' })3. Manual  4. Disabled  S. Skip"
	Write-Host 'Select Option: ' -NoNewline
	switch (Read-Choice $keys) {
		'1' { 'auto' }
		'2' { 'delayed-auto' }
		'3' { 'demand' }
		'4' { 'disabled' }
	}
}

function Set-ServiceTweaks([string]$Group, [switch]$Default, [switch]$Manual) {
	$errors = @()
	if ($Manual) {
		Write-Host 'Manual and Disabled also stop the service, Automatic also starts it.'
	}
	foreach ($service in $serviceTweaks[$Group]) {
		$current = Get-ServiceStartup $service.Name
		if (-not $current) {
			Write-Host "[SKIPPED] $($service.Name): not installed." -ForegroundColor DarkGray
			continue
		}
		$startup = if ($Manual) { Read-ServiceStartup $service $current }
			elseif ($Default) { $service.Default }
			else { $service.Startup }
		if (-not $startup) {
			continue
		}
		try {
			# Stopping and starting may fail (dependent or trigger-started services), the startup type counts.
			if ($startup -notlike '*auto' -and -not $Default) {
				sc.exe stop $service.Name | Out-Null
			}
			Set-ServiceStartup $service.Name $startup
			if ($startup -like '*auto') {
				sc.exe start $service.Name | Out-Null
			}
			Write-Host "[OK] $($service.Name): $($startupNames[$startup])" -ForegroundColor Green
		}
		catch {
			$errors += $_.Exception.Message
			Write-Host "[FAILED] $($_.Exception.Message)" -ForegroundColor Red
		}
	}
	if ($errors) {
		throw ($errors -join ' ')
	}
}

function Get-ServicePreview([string]$Group) {
	$changes = @(foreach ($service in $serviceTweaks[$Group]) {
			$current = Get-ServiceStartup $service.Name
			if ($current -and $current -ne $service.Startup) {
				"$($service.Name): $($startupNames[$current]) -> $($startupNames[$service.Startup])"
			}
		})
	New-Preview "$($changes.Count) service(s)" $changes
}

function Get-CrossDeviceFile {
	$folders = Get-ChildItem -Path "$env:SystemRoot\SystemApps\MicrosoftWindows.Client.CBS_*" -Directory -ErrorAction SilentlyContinue
	foreach ($folder in $folders) {
		$file = Join-Path $folder.FullName 'CrossDeviceResumeView.dll'
		if ((Test-Path -LiteralPath $file) -or (Test-Path -LiteralPath "$file.bak")) {
			return $file
		}
	}
}

function Grant-FileAccess([string]$Path) {
	Invoke-Tool takeown.exe @('/f', $Path)
	Invoke-Tool icacls.exe @($Path, '/grant', "*$(Get-CurrentUserSid):F")
}

function Disable-CrossDeviceResume {
	$file = Get-CrossDeviceFile
	if (-not $file) {
		Skip-Area 'CrossDeviceResumeView.dll was not found.'
	}
	if (-not (Test-Path -LiteralPath $file)) {
		Write-Host 'CrossDeviceResume is already disabled.' -ForegroundColor Green
		return
	}
	if (Test-Path -LiteralPath "$file.bak") {
		# Windows Update installed a newer file, the old backup is outdated.
		Grant-FileAccess "$file.bak"
		Remove-Item -LiteralPath "$file.bak" -Force
	}
	Get-Process -Name CrossDeviceResume, StartMenuExperienceHost -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
	Grant-FileAccess $file
	Rename-Item -LiteralPath $file -NewName 'CrossDeviceResumeView.dll.bak'
	if ((Test-Path -LiteralPath $file) -or -not (Test-Path -LiteralPath "$file.bak")) {
		throw 'CrossDeviceResumeView.dll could not be renamed.'
	}
	Write-Host 'CrossDeviceResume disabled.' -ForegroundColor Green
}

function Restore-CrossDeviceResume {
	$file = Get-CrossDeviceFile
	if (-not $file) {
		Skip-Area 'CrossDeviceResumeView.dll was not found.'
	}
	if (Test-Path -LiteralPath $file) {
		Write-Host 'CrossDeviceResume is already enabled.' -ForegroundColor Green
		return
	}
	Rename-Item -LiteralPath "$file.bak" -NewName 'CrossDeviceResumeView.dll'
	if (-not (Test-Path -LiteralPath $file)) {
		throw 'CrossDeviceResumeView.dll could not be restored.'
	}
	Write-Host 'CrossDeviceResume restored.' -ForegroundColor Green
}

function Select-CrossDeviceResume {
	Write-Host '[CrossDeviceResume]  1. Disable (CAUTION!)  2. Default  S. Skip: ' -NoNewline
	switch (Read-Choice '1', '2', 'S') {
		'1' { Disable-CrossDeviceResume }
		'2' { Restore-CrossDeviceResume }
	}
}

function Invoke-Steps([scriptblock[]]$Steps) {
	$errors = @()
	foreach ($step in $Steps) {
		try {
			& $step
		}
		catch [OperationCanceledException] {
			Write-Host "[SKIPPED] $($_.Exception.Message)" -ForegroundColor DarkGray
		}
		catch {
			$errors += $_.Exception.Message
		}
	}
	if ($errors) {
		throw ($errors -join ' ')
	}
}

# These have their own area.
$cttOwnArea = 'Restore Point - Create', 'BitLocker - Disable', 'Temporary Files - Remove', 'Disk Cleanup - Run'
$cttRemove = 'Microsoft OneDrive - Remove', 'Microsoft Edge - Remove'
$cttAsked = @('Hibernation - Disable') + $cttRemove

function Get-CttNames([string[]]$Except) {
	$cttTweaks.Keys | Where-Object { $_ -notin $Except }
}

function Invoke-CttSteps([string[]]$Names, [switch]$Dns, [switch]$Default) {
	$cttFailed.Clear()
	foreach ($name in $Names) {
		[void](Invoke-CttTweak $name -Default:$Default)
	}
	if ($Dns) {
		[void](Set-CttDns -Default:$Default)
	}
	if ($cttFailed.Count) {
		throw (($cttFailed.Keys | ForEach-Object { "${_}: $($cttFailed[$_])" }) -join ' ')
	}
}

function Invoke-CttManual {
	$names = @(Get-CttNames $cttOwnArea | Where-Object {
			Confirm-TweakGroup $(if ($cttTweaks[$_].Caution) { "$_ (CAUTION!)" } else { $_ })
		})
	$dns = Confirm-TweakGroup 'DNS - Cloudflare (Malware Blocking)'
	Invoke-CttSteps $names -Dns:$dns
}

function Get-CttPreview {
	$names = @(Get-CttNames ($cttOwnArea + $cttAsked))
	$details = foreach ($name in $names) {
		$name
		foreach ($entry in $cttTweaks[$name].Registry) {
			$current = Get-CttValue $entry
			if ("$current" -ne "$($entry.Value)") {
				"  $($entry.Name): $(if ($null -eq $current) { 'not set' } else { $current }) -> $($entry.Value)"
			}
		}
		foreach ($entry in $cttTweaks[$name].Services) {
			"  $($entry.Name) -> $($startupNames[$entry.Startup])"
		}
	}
	New-Preview "$($names.Count) tweaks, DNS: Cloudflare (malware blocking)" ($details + "DNS: $($cttDns.IPv4 -join ', ')")
}

function Clear-FolderFiles([string]$Path) {
	Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue |
		Remove-Item -Force -ErrorAction SilentlyContinue
}

function Clear-UpdateCache {
	Stop-Service -Name wuauserv -Force -ErrorAction SilentlyContinue
	Clear-FolderFiles "$env:SystemRoot\SoftwareDistribution\Download"
	Start-Service -Name wuauserv -ErrorAction SilentlyContinue
}

function Clear-EventLogs {
	# Windows protects a few logs, so single errors are normal here.
	$ErrorActionPreference = 'Continue'
	foreach ($log in wevtutil.exe el) {
		wevtutil.exe cl $log 2>&1 | Out-Null
	}
}

$cleanupSteps = [ordered]@{
	'Clean user temporary files' = { Clear-Folder $env:TEMP }
	'Clean Windows temporary files' = { Clear-Folder "$env:SystemRoot\Temp" }
	'Clean Windows Prefetch' = { Clear-FolderFiles "$env:SystemRoot\Prefetch" }
	'Clean the Windows Update download cache' = { Clear-UpdateCache }
	'Flush the DNS cache' = { Invoke-Tool ipconfig.exe @('/flushdns') }
	'Permanently clear Windows event logs' = { Clear-EventLogs }
	'Remove old Windows components (Disk Cleanup)' = { Invoke-DiskCleanup }
}

function Invoke-Cleanup([string[]]$Names) {
	$errors = @()
	foreach ($name in $Names) {
		Write-Host "$name..."
		try {
			& $cleanupSteps[$name]
		}
		catch {
			$errors += $_.Exception.Message
		}
	}
	if ($errors) {
		throw ($errors -join ' ')
	}
}

# Same order as in Get-AutoPlan. Backup is the backup folder name of the single script.
$areas = [ordered]@{
	RestorePoint = @{
		Title = 'Restore Point'
		Preview = { New-Preview 'a new one is created first' }
		Apply = { Invoke-CttSteps 'Restore Point - Create' }
		Menu = [ordered]@{
			'1' = New-Option 'Create a restore point (Recommended)' { Invoke-CttSteps 'Restore Point - Create' }
		}
	}
	PowerPlan = @{
		Title = 'Power Plan'
		Preview = { param($Context) New-Preview $Context.Hardware.PowerPlan }
		Apply = { param($Context) Set-PowerPlan $Context.Hardware.PowerPlan }
		Menu = [ordered]@{
			'1' = New-Option 'AMD Ryzen' { Set-PowerPlan 'AMD Ryzen' }
			'2' = New-Option 'AMD Ryzen 9 x3D V2' { Set-PowerPlan 'AMD Ryzen 9 x3D V2' }
			'U' = New-Option 'Ultimate Performance' { Set-PowerPlan 'Ultimate Performance' }
			'B' = New-Option 'Balanced (Windows default)' { Enable-PowerPlan $balancedPlan }
		}
	}
	Performance = @{
		Title = 'Performance Options'
		Preview = { New-Preview 'Optimized' @($presets['3'].Keys | Where-Object { $_ -ne 'Name' } | Sort-Object | ForEach-Object { "${_}: $(if ($presets['3'][$_]) { 'on' } else { 'off' })" }) }
		Apply = { Apply-Preset $presets['3'] }
		Menu = [ordered]@{
			'1' = New-Option 'Default' { Apply-Preset $presets['1'] }
			'2' = New-Option 'Balanced' { Apply-Preset $presets['2'] }
			'3' = New-Option 'Optimized' { Apply-Preset $presets['3'] }
		}
	}
	Game = @{
		Title = 'Game Optimization'
		Backup = 'Game Optimization'
		Preview = { Get-PlanPreview (Get-GamePlan) }
		Apply = { Invoke-PlanArea Game (Get-GamePlan) }
		Menu = [ordered]@{
			'1' = New-Option 'Apply Tweaks' { Invoke-PlanArea Game (Get-GamePlan) }
			'3' = New-Option 'Backup (Restore Previous Settings)' { Restore-PlanArea Game }
		}
	}
	System = @{
		Title = 'System Optimization'
		Backup = 'System Optimization'
		Preview = { Get-PlanPreview (Get-SystemPlan) }
		Apply = { Invoke-PlanArea System (Get-SystemPlan) }
		Menu = [ordered]@{
			'1' = New-Option 'Apply Tweaks' { Invoke-PlanArea System (Get-SystemPlan) }
			'3' = New-Option 'Backup (Restore Previous Settings)' { Restore-PlanArea System }
		}
	}
	WindowsSettings = @{
		Title = 'Windows Settings'
		Backup = 'Windows Settings'
		Preview = { Get-PlanPreview (Get-WindowsPlan) }
		Apply = { Invoke-PlanArea WindowsSettings (Get-WindowsPlan) }
		Menu = [ordered]@{
			'1' = New-Option 'Apply Tweaks' { Invoke-PlanArea WindowsSettings (Get-WindowsPlan) }
			'3' = New-Option 'Backup (Restore Previous Settings)' { Restore-PlanArea WindowsSettings }
			'4' = New-Option 'Manual (Choose Tweaks)' { Invoke-PlanArea WindowsSettings (Get-WindowsPlan -Manual) }
		}
	}
	Nvme = @{
		Title = 'NVMe Native Firmware'
		Backup = 'NVME Native Firmware'
		Preview = { Get-PlanPreview (Get-NvmePlan) }
		Apply = { Invoke-PlanArea Nvme (Get-NvmePlan) }
		Menu = [ordered]@{
			'1' = New-Option 'Apply Tweaks' { Invoke-PlanArea Nvme (Get-NvmePlan) }
			'3' = New-Option 'Backup (Restore Previous Settings)' { Restore-PlanArea Nvme }
		}
	}
	Networking = @{
		Title = 'Optimize Networking'
		Backup = 'Optimize Networking'
		Preview = { param($Context) Get-PlanPreview (Get-NetworkingPlan -SkipAdapterPower:(Test-AskBattery $Context) 3>$null 6>$null) }
		Apply = { param($Context) Invoke-PlanArea Networking (Get-NetworkingPlan -SkipAdapterPower:(Test-AskBattery $Context)) }
		Menu = [ordered]@{
			'1' = New-Option 'Apply Tweaks' { Invoke-PlanArea Networking (Get-NetworkingPlan) }
			'3' = New-Option 'Backup (Restore Previous Settings)' { Restore-PlanArea Networking }
			'4' = New-Option 'Manual (CAUTION!)' { Invoke-PlanArea Networking (Get-NetworkingPlan -Manual) }
		}
	}
	DeviceManager = @{
		Title = 'Device Manager Settings'
		Preview = { New-Preview 'power saving and wake: off' @('EnhancedPowerManagementEnabled, SelectiveSuspendEnabled, SelectiveSuspendOn, WaitWakeEnabled: 0 on every device that has them') }
		Apply = { Set-DevicePower }
		Menu = [ordered]@{
			'1' = New-Option 'Power Savings & Wake: Off (Recommended)' { Set-DevicePower }
			'2' = New-Option 'Power Savings & Wake: Default (On)' { Set-DevicePower -Default }
		}
	}
	BitLocker = @{
		Title = 'BitLocker'
		Preview = { Get-BitLockerPreview }
		Apply = { Disable-AllBitLocker }
		Menu = [ordered]@{
			'1' = New-Option 'BitLocker: Off (Recommended)' { Disable-AllBitLocker }
			'2' = New-Option 'BitLocker: On (opens the Windows settings)' { Start-Process control.exe -ArgumentList '/name microsoft.bitlockerdriveencryption' }
		}
	}
	WebView2 = @{
		Title = 'Edge WebView2'
		Preview = { New-Preview 'off' }
		Apply = { Set-WebView2 }
		Menu = [ordered]@{
			'1' = New-Option 'WebView2 Runtime: Off (CAUTION! WebView based apps will stop working (e.g. Whatsapp etc.).)' { Set-WebView2 }
			'2' = New-Option 'WebView2 Runtime: Default (On)' { Set-WebView2 -Default }
		}
	}
	Msi = @{
		Title = 'MSI Mode'
		Preview = { New-Preview 'on for the graphics card' @('MSISupported: 1 on every display device') }
		Apply = { Invoke-DeviceScript { Set-MsiMode } }
		Menu = [ordered]@{
			'1' = New-Option 'MSI Mode: On (Recommended)' { Invoke-DeviceScript { Set-MsiMode } }
			'2' = New-Option 'MSI Mode: Default' { Invoke-DeviceScript { Set-MsiMode -Default } }
		}
	}
	MemoryCompression = @{
		Title = 'Memory Compression'
		Preview = { New-Preview 'off' }
		Apply = { Set-MemoryCompression $false }
		Menu = [ordered]@{
			'1' = New-Option 'Memory Compression: Off (Recommended)' { Set-MemoryCompression $false }
			'2' = New-Option 'Memory Compression: Default (On)' { Set-MemoryCompression $true }
			'3' = New-Option 'Check Status' { Write-Host "Memory Compression: $(if ((Get-MMAgent).MemoryCompression) { 'On' } else { 'Off' })" }
		}
	}
	P0State = @{
		Title = 'NVIDIA P0 State'
		Preview = { New-Preview 'on' @('DisableDynamicPstate: 1 on every NVIDIA graphics card') }
		Apply = { Invoke-DeviceScript { Set-P0State } }
		Menu = [ordered]@{
			'1' = New-Option 'On (Recommended)' { Invoke-DeviceScript { Set-P0State } }
			'2' = New-Option 'Default (Off)' { Invoke-DeviceScript { Set-P0State -Default } }
		}
	}
	NetworkAdapter = @{
		Title = 'Network Adapter Settings'
		Backup = 'Network Adapter Power Savings and Wake'
		Preview = { Get-PlanPreview (Get-AdapterPlan 3>$null 6>$null) }
		Apply = { Invoke-PlanArea NetworkAdapter (Get-AdapterPlan) }
		Menu = [ordered]@{
			'1' = New-Option 'Apply Tweaks' { Invoke-PlanArea NetworkAdapter (Get-AdapterPlan) }
			'3' = New-Option 'Backup (Restore Previous Settings)' { Restore-PlanArea NetworkAdapter }
		}
	}
	Ctt = @{
		Title = 'CTT Tweaks'
		Preview = { Get-CttPreview }
		Apply = { Invoke-CttSteps (Get-CttNames ($cttOwnArea + $cttAsked)) -Dns }
		Menu = [ordered]@{
			'1' = New-Option 'Apply Tweaks (Recommended)' { Invoke-CttSteps (Get-CttNames ($cttOwnArea + $cttRemove)) -Dns }
			'2' = New-Option 'Apply Tweaks and remove OneDrive and Edge (CAUTION!)' { Invoke-CttSteps (Get-CttNames $cttOwnArea) -Dns }
			'3' = New-Option 'Set CTT Tweaks to default' { Invoke-CttSteps (Get-CttNames 'BitLocker - Disable') -Dns -Default }
			'4' = New-Option 'Manual (Choose Tweaks)' { Invoke-CttManual }
		}
	}
	Hibernation = @{
		Title = 'Hibernation'
		Preview = { New-Preview 'off' }
		Apply = { Invoke-CttSteps 'Hibernation - Disable' }
	}
	Services = @{
		Title = 'Disable Services'
		Preview = { Get-ServicePreview Services }
		Apply = { Set-ServiceTweaks Services }
		Menu = [ordered]@{
			'1' = New-Option 'Disable Services (Recommended)' { Set-ServiceTweaks Services }
			'2' = New-Option 'Disable Services and CrossDeviceResume (CAUTION!)' { Invoke-Steps { Set-ServiceTweaks Services }, { Disable-CrossDeviceResume } }
			'3' = New-Option 'Set Services and CrossDeviceResume to default' { Invoke-Steps { Set-ServiceTweaks Services -Default }, { Restore-CrossDeviceResume } }
			'4' = New-Option 'Manual (Choose Services)' { Invoke-Steps { Set-ServiceTweaks Services -Manual }, { Select-CrossDeviceResume } }
		}
	}
	CrossDeviceResume = @{
		Title = 'CrossDeviceResume'
		Preview = { New-Preview 'off' }
		Apply = { Disable-CrossDeviceResume }
	}
	NetworkServices = @{
		Title = 'Disable Network Services'
		Preview = { Get-ServicePreview NetworkServices }
		Apply = { Set-ServiceTweaks NetworkServices }
		Menu = [ordered]@{
			'1' = New-Option 'Disable Network Services (CAUTION!)' { Set-ServiceTweaks NetworkServices }
			'2' = New-Option 'Set Network Services to default' { Set-ServiceTweaks NetworkServices -Default }
			'3' = New-Option 'Manual (Choose Services)' { Set-ServiceTweaks NetworkServices -Manual }
		}
	}
	ManufacturerServices = @{
		Title = 'Disable Common Manufacturer Services'
		Preview = { Get-ServicePreview ManufacturerServices }
		Apply = { Set-ServiceTweaks ManufacturerServices }
		Menu = [ordered]@{
			'1' = New-Option 'Disable Common Manufacturer Services (Recommended)' { Set-ServiceTweaks ManufacturerServices }
			'2' = New-Option 'Set Common Manufacturer Services to default' { Set-ServiceTweaks ManufacturerServices -Default }
			'3' = New-Option 'Manual (Choose Services)' { Set-ServiceTweaks ManufacturerServices -Manual }
		}
	}
	OneDrive = @{
		Title = 'Remove OneDrive'
		Preview = { New-Preview 'remove' }
		Apply = { Invoke-CttSteps 'Microsoft OneDrive - Remove' }
	}
	Edge = @{
		Title = 'Remove Edge'
		Preview = { New-Preview 'remove' }
		Apply = { Invoke-CttSteps 'Microsoft Edge - Remove' }
	}
	NvidiaGuide = @{
		Title = 'NVIDIA Settings'
		Preview = { New-Preview 'step by step' }
		Apply = { Show-NvidiaGuide }
		Menu = [ordered]@{
			'1' = New-Option 'Show the recommended settings step by step' { Show-NvidiaGuide }
		}
	}
	Cleanup = @{
		Title = 'Clean System'
		Preview = { New-Preview 'temp files, update cache, event logs, old update versions' @($cleanupSteps.Keys) }
		Apply = { Invoke-Cleanup $cleanupSteps.Keys }
		Menu = [ordered]@{
			'1' = New-Option 'Run System Cleanup (Recommended)' { Invoke-Cleanup $cleanupSteps.Keys }
			'4' = New-Option 'Manual (Choose Cleanup Steps)' { Invoke-Cleanup ($cleanupSteps.Keys | Where-Object { Confirm-TweakGroup $_ }) }
		}
	}
}

function Invoke-Area([string]$Id, $Context, [scriptblock]$Action = $areas[$Id].Apply) {
	$title = $areas[$Id].Title
	Write-Host ''
	Write-Host "--- $title ---" -ForegroundColor Cyan
	try {
		& $Action $Context | Out-Null
		Add-Result $title 'OK'
		Write-Host 'Done.' -ForegroundColor Green
	}
	catch [OperationCanceledException] {
		Add-Result $title 'SKIPPED' $_.Exception.Message
		Write-Host "Skipped: $($_.Exception.Message)" -ForegroundColor DarkGray
	}
	catch {
		Add-Result $title 'FAILED' $_.Exception.Message
		Write-Host "Failed: $($_.Exception.Message)" -ForegroundColor Red
	}
}

$nvidiaAppPages = [ordered]@{
	'Graphics > Global Settings' = [ordered]@{
		'DLSS Override (all entries)' = 'Use 3D app setting'
		'Smooth Motion' = 'Off'
		'Low Latency Mode' = 'On'
		'CUDA Memory Fallback' = 'Driver Default'
		'DSR - Factors' = 'Off'
		'GPU App Assignment' = 'your NVIDIA card'
		'Image Scaling' = 'Off'
		'Max Frame Rate' = 'Off'
		'Monitor Technology' = 'Fixed Refresh'
		'OpenGL GDI Compatibility' = 'Prefer performance'
		'Power Management Mode' = 'Prefer maximum performance'
		'RTX Dynamic Vibrance' = 'Off'
		'Shader Cache' = 'Size: Unlimited, Shader Compiler: On'
		'Vertical Sync' = 'Off'
		'Virtual Reality - Variable Rate Super Sampling' = 'Off'
		'Vulkan/OpenGL Present Method' = 'Auto'
	}
	'Graphics > Global Settings > Show Legacy Settings' = [ordered]@{
		'Anisotropic Filtering' = 'Off'
		'Antialiasing - FXAA' = 'Off'
		'Antialiasing - Transparency' = 'Off'
		'Background Application Max Frame Rate' = 'Off'
		'Multi-Frame Sampled AA (MFAA)' = 'Off'
		'PhysX' = 'your NVIDIA card'
		'Texture Filtering - Anisotropic Sample Optimization' = 'On'
		'Texture Filtering - Negative LOD Bias' = 'Allow'
		'Texture Filtering - Quality' = 'High performance'
		'Texture Filtering - Trilinear Optimization' = 'On'
	}
	'System > Displays > Scaling' = [ordered]@{
		'Mode' = 'No Scaling'
		'Scaling Device' = 'GPU'
		'Override the scaling mode set by games and programs' = 'unchecked'
	}
	'System > Performance' = [ordered]@{
		'Automatic tuning' = 'On, if your card offers it'
	}
	'Settings > Features and About' = [ordered]@{
		'NVIDIA overlay' = 'On'
		'Game filters and Photo mode' = 'Off'
		'Automatically download drivers' = 'On'
		'Automatically optimize newly added games and apps' = 'Off'
		'Allow Agents to control NVIDIA App' = 'Off'
		'About: telemetry' = 'Off, if available'
	}
}

$nvidiaPanelPages = [ordered]@{
	'Adjust image settings with preview' = [ordered]@{
		'Selected option' = 'Use the advanced 3D image settings'
	}
	'Manage 3D settings > Global Settings' = [ordered]@{
		'Image Scaling' = 'Off'
		'Ambient Occlusion' = 'Off'
		'Anisotropic filtering' = 'Off'
		'Antialiasing - FXAA' = 'Off'
		'Antialiasing - Gamma correction' = 'Off'
		'Antialiasing - Mode' = 'Off'
		'Background Max Frame Rate' = 'Off'
		'CUDA - GPUs' = 'All'
		'CUDA - Sysmem Fallback Policy' = 'Driver Default'
		'DSR - Factors' = 'Off'
		'Low Latency Mode' = 'On'
		'Max Frame Rate' = 'Off'
		'Monitor Technology' = 'Fixed Refresh'
		'Multi-Frame Sampled AA (MFAA)' = 'Off'
		'OpenGL GDI compatibility' = 'Prefer performance'
		'OpenGL rendering GPU' = 'your NVIDIA card'
		'Power management mode' = 'Prefer maximum performance'
		'Preferred refresh rate' = 'Highest available'
		'Shader Cache Size' = 'Unlimited'
		'Texture filtering - Anisotropic sample optimisation' = 'On'
		'Texture filtering - Negative LOD bias' = 'Allow'
		'Texture filtering - Quality' = 'High performance'
		'Texture filtering - Trilinear optimisation' = 'On'
		'Threaded optimisation' = 'Auto'
		'Triple buffering' = 'Off'
		'Vertical sync' = 'Off'
		'Virtual Reality pre-rendered frames' = '1'
		'Virtual Reality - Variable Rate Super Sampling' = 'Off'
		'Vulkan/OpenGL present method' = 'Auto'
	}
	'Configure Surround, PhysX' = [ordered]@{
		'PhysX processor' = 'your NVIDIA card'
		'Surround' = 'unchecked'
	}
	'Change resolution' = [ordered]@{
		'Resolution' = 'the native one of your display'
		'Refresh rate' = 'the highest one'
		'Colour settings' = 'Use default colour settings'
	}
	'Adjust desktop size and position' = [ordered]@{
		'Scaling mode' = 'No scaling'
		'Perform scaling on' = 'GPU'
		'Override the scaling mode set by games and programs' = 'unchecked'
	}
}

function Show-NvidiaGuide {
	$app = "$env:ProgramFiles\NVIDIA Corporation\NVIDIA App\CEF\NVIDIA App.exe"
	if (Test-Path -LiteralPath $app) {
		$name = 'NVIDIA App'
		$pages = $nvidiaAppPages
		Start-Process -FilePath $app
	}
	else {
		$package = Get-AppxPackage NVIDIACorp.NVIDIAControlPanel | Select-Object -First 1
		if (-not $package) {
			Skip-Area 'Neither the NVIDIA App nor the NVIDIA Control Panel is installed.'
		}
		$name = 'NVIDIA Control Panel'
		$pages = $nvidiaPanelPages
		$appId = @((Get-AppxPackageManifest $package).Package.Applications.Application)[0].Id
		Start-Process -FilePath explorer.exe -ArgumentList "shell:AppsFolder\$($package.PackageFamilyName)!$appId"
	}

	Write-Host "The $name is opening. Set these values there, this script does not change them itself."
	Write-Host 'Some entries are missing on older cards or drivers, skip those.'
	$number = 0
	foreach ($page in $pages.Keys) {
		$number++
		Write-Host ''
		Write-Host "[$number/$($pages.Count)] $page" -ForegroundColor Cyan
		foreach ($setting in $pages[$page].Keys) {
			Write-Host "  $($setting.PadRight(52)): $($pages[$page][$setting])"
		}
		Write-Host ''
		Write-Host $(if ($number -lt $pages.Count) { 'Press any key for the next page...' } else { 'Press any key when you are done...' }) -ForegroundColor Gray
		[void][Console]::ReadKey($true)
	}
}

$questions = @{
	PowerPlan = 'Switch to the performance power plan (uses more battery)'
	DeviceManager = 'Turn off power saving for USB and other devices (uses more battery)'
	P0State = 'Always run the NVIDIA card at full clock speed (uses more battery)'
	NetworkAdapter = 'Turn off power saving for the network adapters (uses more battery)'
	Hibernation = 'Turn off hibernation (an empty battery then means losing unsaved work)'
	OneDrive = 'Remove OneDrive'
	Edge = 'Remove Microsoft Edge'
	NvidiaGuide = 'Go through the NVIDIA settings step by step'
}
$cloudFilesNote = 'Files that exist only in the cloud can then only be opened in the browser.'

function Get-AreaPreview([string]$Id, $Context) {
	try {
		& $areas[$Id].Preview $Context
	}
	catch {
		New-Preview "could not be checked: $($_.Exception.Message)"
	}
}

function Show-Preview($Plan, $Context) {
	Show-Title $(if ($Context.All) { 'Auto All (CAUTION!)' } else { 'Auto' })
	Write-Host 'Checking your PC, nothing is changed yet...' -ForegroundColor Gray
	$previews = [ordered]@{}
	foreach ($step in $Plan) {
		$previews[$step.Id] = Get-AreaPreview $step.Id $Context
	}

	while ($true) {
		Show-Title $(if ($Context.All) { 'Auto All (CAUTION!)' } else { 'Auto' })
		Write-Host 'Will be changed:' -ForegroundColor Cyan
		foreach ($step in $Plan | Where-Object Mode -EQ 'Run') {
			Write-Host "  $($areas[$step.Id].Title.PadRight(38))$($previews[$step.Id].Summary)"
		}
		Write-Host "  $('OneDrive sync'.PadRight(38))off"

		if ($Context.All) {
			Write-Host ''
			Write-Host 'CAUTION!' -ForegroundColor Yellow
			Write-Host '  WebView2 off: apps like WhatsApp stop working.' -ForegroundColor Yellow
			Write-Host '  CrossDeviceResume off: you can no longer continue apps from your phone on this PC.' -ForegroundColor Yellow
			Write-Host '  Network services on Manual: shared folders and network printers may stop working.' -ForegroundColor Yellow
			if ($previews.Contains('OneDrive')) {
				Write-Host "  OneDrive is removed. $cloudFilesNote" -ForegroundColor Yellow
			}
			if ($Context.Hardware.IsLaptop) {
				Write-Host '  Laptop: the tweaks that use more battery are applied without asking.' -ForegroundColor Yellow
			}
		}
		if ($Context.Hardware.IsDomainJoined) {
			Write-Host ''
			Write-Host 'This PC belongs to a domain. The DNS change and the disabled Netlogon service can break the logon.' -ForegroundColor Yellow
		}

		$asked = @($Plan | Where-Object Mode -EQ 'Ask')
		if ($asked) {
			Write-Host ''
			Write-Host 'You will be asked at the end:' -ForegroundColor Cyan
			foreach ($step in $asked) {
				Write-Host "  $($questions[$step.Id])"
			}
		}
		Write-Host ''
		Write-Host 'Cannot be undone:' -ForegroundColor Cyan
		Write-Host '  Deleted temp files, event logs, update cache, old update versions, Windows AI package'
		Write-Host '  Everything else can be reset under "3. Manual".'
		Write-Host ''
		Write-Host '1. Start'
		Write-Host '2. Show every change'
		Write-Host '0. Cancel'
		Write-Host ''
		Write-Host 'Select Option: ' -NoNewline
		$choice = Read-Choice '1', '2', '0'
		if ($choice -ne '2') {
			return $choice -eq '1'
		}

		foreach ($id in $previews.Keys) {
			Write-Host ''
			Write-Host "$($areas[$id].Title): $($previews[$id].Summary)" -ForegroundColor Cyan
			foreach ($detail in $previews[$id].Details) {
				Write-Host "  $detail"
			}
		}
		Write-Host ''
		Write-Host 'Press any key to go back...' -ForegroundColor Gray
		[void][Console]::ReadKey($true)
	}
}

# Same mutex as in the single scripts, so that two of them never write at the same time.
function Invoke-Locked([scriptblock]$Action) {
	$mutex = [Threading.Mutex]::new($false, 'Global\SimpleOptimizer-TweakState')
	$locked = $false
	try {
		try {
			$locked = $mutex.WaitOne(0)
		}
		catch [Threading.AbandonedMutexException] {
			$locked = $true
		}
		if (-not $locked) {
			Write-Host 'Another Simple Optimizer backup, apply or restore is running.' -ForegroundColor Red
			Wait-ForExit
			return 1
		}
		& $Action
	}
	finally {
		if ($locked) {
			$mutex.ReleaseMutex()
		}
		$mutex.Dispose()
	}
}

# Keys pressed while the tweaks are running must not answer the next question.
function Clear-KeyBuffer {
	while ([Console]::KeyAvailable) {
		[void][Console]::ReadKey($true)
	}
}

function Complete-Run {
	Clear-KeyBuffer
	Write-Host ''
	Write-Title 'Summary'
	foreach ($result in $results) {
		$color = @{ OK = 'Green'; FAILED = 'Red'; SKIPPED = 'DarkGray' }[$result.Status]
		Write-Host "[$($result.Status)] $($result.Area)$(if ($result.Reason) { ": $($result.Reason)" })" -ForegroundColor $color
	}
	Write-Host ''
	Write-Host "Backups: $(Join-Path (Get-ScriptFolder) 'Backup')" -ForegroundColor Cyan
	Write-Host 'Restart Windows so that all settings take effect.' -ForegroundColor Cyan
	Write-Host ''
	if (Confirm-TweakGroup 'Restart now') {
		try {
			Invoke-Tool shutdown.exe @('/r', '/t', '0')
		}
		catch {
			Write-Host $_.Exception.Message -ForegroundColor Red
			Wait-ForExit
		}
	}
	return [int](@($results | Where-Object Status -EQ 'FAILED').Count -gt 0)
}

# Returns the exit code, or nothing if it was cancelled in the preview.
function Invoke-Auto($Hardware, [switch]$All) {
	$context = [pscustomobject]@{ Hardware = $Hardware; All = [bool]$All }
	$plan = @(Get-AutoPlan $Hardware -All:$All | Where-Object {
			$_.Mode -ne 'Skip' -and
			($_.Id -ne 'OneDrive' -or (Test-OneDriveInstalled)) -and
			($_.Id -ne 'Edge' -or (Test-EdgeInstalled))
		})
	if (-not (Show-Preview $plan $context)) {
		return
	}

	Invoke-Locked {
		$results.Clear()
		Invoke-Area RestorePoint $context
		Clear-KeyBuffer
		if ($results[0].Status -eq 'FAILED' -and -not (Confirm-TweakGroup 'There is no restore point. Continue anyway')) {
			Write-Host 'Stopped, no tweak was applied.' -ForegroundColor Cyan
			Wait-ForExit
			return 1
		}

		foreach ($step in $plan | Where-Object { $_.Mode -eq 'Run' -and $_.Id -notin 'RestorePoint', 'Cleanup' }) {
			Invoke-Area $step.Id $context
		}
		foreach ($step in $plan | Where-Object Mode -EQ 'Ask') {
			Clear-KeyBuffer
			Write-Host ''
			if ($step.Id -eq 'OneDrive') {
				Write-Host $cloudFilesNote -ForegroundColor Yellow
			}
			if (Confirm-TweakGroup $questions[$step.Id]) {
				Invoke-Area $step.Id $context
			}
			else {
				Add-Result $areas[$step.Id].Title 'SKIPPED' 'not selected.'
			}
		}
		# Can take several minutes, so it comes after the last question.
		Invoke-Area Cleanup $context
		Restart-Explorer
		Complete-Run
	}
}

function Get-AreaNote([string]$Id, $Hardware) {
	switch ($Id) {
		'PowerPlan' { "Recommended for this PC: $($Hardware.PowerPlan)" }
		'Nvme' { if (-not $Hardware.HasNvme) { 'No NVMe SSD was detected.' } }
		'P0State' { if (-not $Hardware.HasNvidia) { 'No NVIDIA graphics card was detected.' } }
	}
}

function Invoke-Manual($Hardware) {
	$context = [pscustomobject]@{ Hardware = $Hardware; All = $false }
	$ids = @($areas.Keys | Where-Object { $areas[$_].Menu -and ($_ -ne 'NvidiaGuide' -or $Hardware.HasNvidia) })

	Invoke-Locked {
		$results.Clear()
		foreach ($id in $ids) {
			$menu = $areas[$id].Menu
			Show-Title $areas[$id].Title
			$note = Get-AreaNote $id $Hardware
			if ($note) {
				Write-Host $note -ForegroundColor Yellow
				Write-Host ''
			}
			foreach ($key in $menu.Keys) {
				Write-Host "$key. $($menu[$key].Text)"
			}
			Write-Host 'S. Skip'
			Write-Host '0. Exit'
			Write-Host ''
			Write-Host 'Select Option: ' -NoNewline
			$choice = Read-Choice (@($menu.Keys) + 'S' + '0')
			if ($choice -eq '0') {
				break
			}
			if ($choice -eq 'S') {
				continue
			}
			Invoke-Area $id $context $menu[$choice].Action
			Clear-KeyBuffer
			Write-Host ''
			Write-Host 'Press any key to continue...' -ForegroundColor Gray
			[void][Console]::ReadKey($true)
		}

		if ($results.Count -eq 0) {
			Show-Title 'Manual'
			Write-Host 'Nothing was changed.' -ForegroundColor Cyan
			Wait-ForExit
			return 0
		}
		if ($results.Area -contains $areas.Ctt.Title) {
			Restart-Explorer
		}
		Complete-Run
	}
}

function Write-Title([string]$Title) {
	Write-Host '==========================================='
	Write-Host $Title
	Write-Host '==========================================='
	Write-Host ''
}

function Show-Title([string]$Title) {
	Clear-Host
	Write-Title $Title
}

function Get-HardwareText($Hardware) {
	$parts = @(
		if ($Hardware.IsLaptop) { 'Laptop' } else { 'Desktop' }
		$Hardware.CpuName
		$Hardware.GpuName
		if ($Hardware.HasNvme) { 'NVMe SSD' }
		if ($Hardware.IsDomainJoined) { 'Domain PC' }
	)
	$parts -join ' | '
}

function Wait-ForExit {
	Write-Host ''
	Write-Host 'Press any key to exit...' -ForegroundColor Gray
	[void][Console]::ReadKey($true)
}

function Invoke-MainMenu {
	$Host.UI.RawUI.WindowTitle = 'Instant Optimizer'
	if (Test-StartedFromZip) {
		Show-Title 'Instant Optimizer'
		Write-Host 'Extract the ZIP to a normal folder first and start the script from there.' -ForegroundColor Red
		Write-Host 'In the temp folder the backups would be deleted and the power plans are missing.' -ForegroundColor Red
		Wait-ForExit
		return 1
	}

	$hardware = Get-Hardware
	while ($true) {
		Show-Title 'Instant Optimizer'
		Write-Host "Detected: $(Get-HardwareText $hardware)" -ForegroundColor Cyan
		Write-Host ''
		Write-Host '1. Auto (Recommended)'
		Write-Host '2. Auto All (CAUTION!)'
		Write-Host '3. Manual (Choose Tweaks)'
		Write-Host '0. Exit'
		Write-Host ''
		Write-Host 'Select Option: ' -NoNewline
		$choice = Read-Choice '1', '2', '3', '0'
		$exitCode = switch ($choice) {
			'1' { Invoke-Auto $hardware }
			'2' { Invoke-Auto $hardware -All }
			'3' { Invoke-Manual $hardware }
			'0' { 0 }
		}
		if ($null -ne $exitCode) {
			return $exitCode
		}
	}
}

try {
	exit (Invoke-MainMenu)
}
catch {
	Write-Host "Unexpected error: $($_.Exception.Message)" -ForegroundColor Red
	Wait-ForExit
	exit 1
}
