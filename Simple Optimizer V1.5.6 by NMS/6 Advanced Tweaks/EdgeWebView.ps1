# SCRIPT RUN AS ADMIN
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]"Administrator")) {
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$Host.UI.RawUI.WindowTitle = 'Microsoft Edge WebView2 Runtime (Administrator)'
$Host.UI.RawUI.BackgroundColor = 'Black'
$Host.PrivateData.ProgressBackgroundColor = 'Black'
$Host.PrivateData.ProgressForegroundColor = 'White'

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
        -Arguments @('/F', $Path, '/R', '/D', 'Y') `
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

function Start-EdgeUpdateServices {
    foreach ($name in @('edgeupdate', 'edgeupdatem')) {
        $service = Get-Service -Name $name -ErrorAction SilentlyContinue
        if ($null -eq $service -or $service.Status -ne 'Stopped' -or $service.StartType -eq 'Disabled') {
            continue
        }

        try {
            Start-Service -InputObject $service -ErrorAction Stop
        }
        catch {
            Write-Host "  Could not start service '$name'." -ForegroundColor Yellow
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
    Write-Host 'Stopping Edge Update services and WebView2 processes...' -ForegroundColor Cyan
    Stop-EdgeUpdateServices
    Stop-WebViewProcesses | Out-Null

    foreach ($installation in (Get-WebViewInstallations)) {
        if (-not (Test-Path -LiteralPath $installation.WebViewPath -PathType Container)) {
            continue
        }

        Write-Host "Removing ownership and read-only protection from '$($installation.WebViewPath)'..." -ForegroundColor Cyan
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

    Start-EdgeUpdateServices

    if (-not $script:HasErrors) {
        Write-Host "`nWebView2 Runtime is now set to default!" -ForegroundColor Green
    }
    else {
        Write-Host "`nWebView2 Runtime could not be fully restored." -ForegroundColor Red
    }
}

while ($true) {
    Clear-Host
    Write-Host '========================================='
    Write-Host 'Microsoft Edge WebView2 Runtime'
    Write-Host '========================================='
    Write-Host ''
    Write-Host '1. WebView2 Runtime: Off (CAUTION!! WebView based apps will stop working! (e.g. Whatsapp etc.))'
    Write-Host '2. WebView2 Runtime: Default'
    Write-Host '0. Exit'
    Write-Host ''
    Write-Host 'Select option: ' -NoNewline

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
            Disable-WebView2
            Write-Host "`nPress any key to exit..." -ForegroundColor Gray
            $null = [Console]::ReadKey($true)
            exit
        }
        '2' {
            Clear-Host
            Restore-WebView2
            Write-Host "`nPress any key to exit..." -ForegroundColor Gray
            $null = [Console]::ReadKey($true)
            exit
        }
    }
}
