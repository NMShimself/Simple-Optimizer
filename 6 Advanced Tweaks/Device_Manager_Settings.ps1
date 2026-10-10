# SCRIPT RUN AS ADMIN
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]"Administrator")) {
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$Host.UI.RawUI.WindowTitle = "Device Manager Power Savings (Administrator)"
$Host.UI.RawUI.BackgroundColor = "Black"
$Host.PrivateData.ProgressBackgroundColor = "Black"
$Host.PrivateData.ProgressForegroundColor = "White"

$deviceTypes = @("ACPI", "HID", "PCI", "USB")

function Get-DeviceRegistryKeys {
    param(
        [string]$DeviceType,
        [string]$ChildName
    )

    $path = "HKLM:\SYSTEM\CurrentControlSet\Enum\$DeviceType"
    if (-not (Test-Path -Path $path)) {
        return @()
    }
    Get-ChildItem -Path $path -Recurse -ErrorAction SilentlyContinue |
    Where-Object { $_.PSChildName -eq $ChildName }
}

function Set-RegistryDword {
    param(
        [string]$Path,
        [string]$Name,
        [int]$Value
    )
    New-ItemProperty -Path $Path -Name $Name -PropertyType DWord -Value $Value -Force -ErrorAction SilentlyContinue | Out-Null
}

function Set-RegistryBinary {
    param(
        [string]$Path,
        [string]$Name,
        [byte[]]$Value
    )
    New-ItemProperty -Path $Path -Name $Name -PropertyType Binary -Value $Value -Force -ErrorAction SilentlyContinue | Out-Null
}

function Remove-RegistryValue {
    param(
        [string]$Path,
        [string]$Name
    )
    Remove-ItemProperty -Path $Path -Name $Name -Force -ErrorAction SilentlyContinue
}

function Disable-DevicePowerSavings {
    # Registry-based approach
    foreach ($dev in $deviceTypes) {
        Write-Host "  Processing $dev..." -ForegroundColor DarkCyan
        $paramKeys = Get-DeviceRegistryKeys -DeviceType $dev -ChildName "Device Parameters"
        foreach ($key in $paramKeys) {
            Set-RegistryDword -Path $key.PSPath -Name "EnhancedPowerManagementEnabled" -Value 0
            Set-RegistryBinary -Path $key.PSPath -Name "SelectiveSuspendEnabled" -Value ([byte[]]@(0x00))
            Set-RegistryDword -Path $key.PSPath -Name "SelectiveSuspendOn" -Value 0
            Set-RegistryDword -Path $key.PSPath -Name "WaitWakeEnabled" -Value 0
        }

        $wdfKeys = Get-DeviceRegistryKeys -DeviceType $dev -ChildName "WDF"
        foreach ($key in $wdfKeys) {
            Set-RegistryDword -Path $key.PSPath -Name "IdleInWorkingState" -Value 0
        }
    }


}

function Restore-DevicePowerSavingsDefault {
    # Registry-based approach
    foreach ($dev in $deviceTypes) {
        Write-Host "  Processing $dev..." -ForegroundColor DarkCyan
        $paramKeys = Get-DeviceRegistryKeys -DeviceType $dev -ChildName "Device Parameters"
        foreach ($key in $paramKeys) {
            Remove-RegistryValue -Path $key.PSPath -Name "EnhancedPowerManagementEnabled"
            Remove-RegistryValue -Path $key.PSPath -Name "SelectiveSuspendEnabled"
            Remove-RegistryValue -Path $key.PSPath -Name "SelectiveSuspendOn"
            Remove-RegistryValue -Path $key.PSPath -Name "WaitWakeEnabled"
        }

        $wdfKeys = Get-DeviceRegistryKeys -DeviceType $dev -ChildName "WDF"
        foreach ($key in $wdfKeys) {
            Remove-RegistryValue -Path $key.PSPath -Name "IdleInWorkingState"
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
    Write-Host "2. Power Savings & Wake: Default"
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
            Write-Host "`nPower Savings is now turned OFF!" -ForegroundColor Green
            Write-Host "`nPress any key to exit..." -ForegroundColor Gray
            $null = [Console]::ReadKey($true)
            exit
        }
        '2' {
            Clear-Host
            Write-Host "Applying Power Savings: Default...`n" -ForegroundColor Cyan
            Restore-DevicePowerSavingsDefault
            Write-Host "`nPower Savings is now turned back on (Default)!" -ForegroundColor Green
            Write-Host "`nPress any key to exit..." -ForegroundColor Gray
            $null = [Console]::ReadKey($true)
            exit
        }
    }
}
