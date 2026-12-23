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
$tweakTitle = 'Optimize Networking'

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

function Get-TweakPlan([switch]$Manual) {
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
	$setPower = -not $Manual -or (Confirm-TweakGroup 'Stop Windows from turning off the network adapter')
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
	Write-Host '4. Manual (CAUTION!)'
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
				Write-Host 'No supported tweaks selected.' -ForegroundColor Cyan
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
