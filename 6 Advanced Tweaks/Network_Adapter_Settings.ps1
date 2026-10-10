# SCRIPT RUN AS ADMIN
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]"Administrator")) {
        Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
        exit
}

$Host.UI.RawUI.WindowTitle = "Network Adapter Power Settings (Administrator)"
$Host.UI.RawUI.BackgroundColor = "Black"
$Host.PrivateData.ProgressBackgroundColor = "Black"
$Host.PrivateData.ProgressForegroundColor = "White"

$basePath = "HKLM:\System\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}"

# All power saving & wake values to disable (set to "0")
$disableValues = @(
        @{ Name = "AdvancedEEE"; Type = "String" }
        @{ Name = "*EEE"; Type = "String" }
        @{ Name = "EEELinkAdvertisement"; Type = "String" }
        @{ Name = "SipsEnabled"; Type = "String" }
        @{ Name = "ULPMode"; Type = "String" }
        @{ Name = "GigaLite"; Type = "String" }
        @{ Name = "EnableGreenEthernet"; Type = "String" }
        @{ Name = "PowerSavingMode"; Type = "String" }
        @{ Name = "S5WakeOnLan"; Type = "String" }
        @{ Name = "*WakeOnMagicPacket"; Type = "String" }
        @{ Name = "*WakeOnMagicPacketFromS5"; Type = "String" }
        @{ Name = "*ModernStandbyWoLMagicPacket"; Type = "String" }
        @{ Name = "*WakeOnPattern"; Type = "String" }
        @{ Name = "WakeOnLink"; Type = "String" }
)

function Get-AdapterKeys {
        $keys = Get-ChildItem -Path $basePath -ErrorAction SilentlyContinue
        foreach ($key in $keys) {
                if ($key.PSChildName -match '^\d{4}$') {
                        $key
                }
        }
}

function Disable-AdapterPowerSavings {
        $adapterKeys = @(Get-AdapterKeys)
        Write-Host "  Found $($adapterKeys.Count) adapter(s)..." -ForegroundColor DarkCyan

        foreach ($key in $adapterKeys) {
                # disable adapter powersaving & wake
                Set-ItemProperty -Path $key.PSPath -Name "PnPCapabilities" -Value 24 -Type DWord -Force -ErrorAction SilentlyContinue

                # disable all power saving & wake values
                foreach ($val in $disableValues) {
                        Set-ItemProperty -Path $key.PSPath -Name $val.Name -Value "0" -Type $val.Type -Force -ErrorAction SilentlyContinue
                }
        }
}

function Restore-AdapterPowerSavingsDefault {
        $adapterKeys = @(Get-AdapterKeys)
        Write-Host "  Found $($adapterKeys.Count) adapter(s)..." -ForegroundColor DarkCyan

        foreach ($key in $adapterKeys) {
                # revert adapter powersaving & wake
                Remove-ItemProperty -Path $key.PSPath -Name "PnPCapabilities" -Force -ErrorAction SilentlyContinue

                # revert all power saving & wake values
                foreach ($val in $disableValues) {
                        Remove-ItemProperty -Path $key.PSPath -Name $val.Name -Force -ErrorAction SilentlyContinue
                }
        }
}

while ($true) {
        Clear-Host
        Write-Host "============================================="
        Write-Host "Network Adapter Power Savings & Wake"
        Write-Host "============================================="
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
                        Write-Host "Network Adapter Power Savings & Wake: Off...`n" -ForegroundColor Cyan
                        Disable-AdapterPowerSavings
                        Write-Host "`nNetwork adapter power savings & wake DISABLED!`n" -ForegroundColor Green
                        Write-Host "`nPress any key to exit..." -ForegroundColor Gray
                        $null = [Console]::ReadKey($true)
                        exit
                }
                '2' {
                        Clear-Host
                        Write-Host "Network Adapter Power Savings & Wake: Default...`n" -ForegroundColor Cyan
                        Restore-AdapterPowerSavingsDefault
                        Write-Host "`nNetwork adapter power savings & wake ENABLED!`n" -ForegroundColor Green
                        Write-Host "`nPress any key to exit..." -ForegroundColor Gray
                        $null = [Console]::ReadKey($true)
                        exit
                }
        }
}