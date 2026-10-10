# SCRIPT RUN AS ADMIN
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]"Administrator")) {
        Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
        exit
}

$Host.UI.RawUI.WindowTitle = "MSI Mode Configuration (Administrator)"
$Host.UI.RawUI.BackgroundColor = "Black"
$Host.PrivateData.ProgressBackgroundColor = "Black"
$Host.PrivateData.ProgressForegroundColor = "White"

while ($true) {
        Clear-Host
        Write-Host "=========================="
        Write-Host "MSI Mode Configuration"
        Write-Host "=========================="
        Write-Host ""
        Write-Host "1. Msi Mode: On (Recommended)"
        Write-Host "2. Msi Mode: Off"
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

                        # get all gpu driver ids
                        $gpuDevices = Get-PnpDevice -Class Display -ErrorAction SilentlyContinue
            
                        foreach ($gpu in $gpuDevices) {
                                $instanceID = $gpu.InstanceId
                                $regPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$instanceID\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
                
                                # enable msi mode for all gpus
                                if (-not (Test-Path $regPath)) { New-Item -Path $regPath -Force | Out-Null }
                                Set-ItemProperty -Path $regPath -Name "MSISupported" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue | Out-Null
                        }

                        # display msi mode for all gpus
                        foreach ($gpu in $gpuDevices) {
                                $instanceID = $gpu.InstanceId
                                $regPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$instanceID\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
                
                                try {
                                        $msiSupported = Get-ItemProperty -Path $regPath -Name "MSISupported" -ErrorAction Stop
                                        Write-Output "$instanceID"
                                        Write-Output "MSISupported: $($msiSupported.MSISupported)"
                                }
                                catch {
                                        Write-Output "$instanceID"
                                        Write-Output "MSISupported: Not found or error accessing the registry."
                                }
                                Write-Output ""
                        }

                        Write-Host "Press any key to exit..." -ForegroundColor Gray
                        $null = [Console]::ReadKey($true)
                        exit
                }
                '2' {
                        Clear-Host
                        Write-Host "Msi Mode: Off...`n" -ForegroundColor Cyan

                        # get all gpu driver ids
                        $gpuDevices = Get-PnpDevice -Class Display -ErrorAction SilentlyContinue
            
                        foreach ($gpu in $gpuDevices) {
                                $instanceID = $gpu.InstanceId
                                $regPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$instanceID\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
                
                                # disable msi mode for all gpus
                                if (-not (Test-Path $regPath)) { New-Item -Path $regPath -Force | Out-Null }
                                Set-ItemProperty -Path $regPath -Name "MSISupported" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue | Out-Null
                        }

                        # display msi mode for all gpus
                        foreach ($gpu in $gpuDevices) {
                                $instanceID = $gpu.InstanceId
                                $regPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$instanceID\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
                
                                try {
                                        $msiSupported = Get-ItemProperty -Path $regPath -Name "MSISupported" -ErrorAction Stop
                                        Write-Output "$instanceID"
                                        Write-Output "MSISupported: $($msiSupported.MSISupported)"
                                }
                                catch {
                                        Write-Output "$instanceID"
                                        Write-Output "MSISupported: Not found or error accessing the registry."
                                }
                                Write-Output ""
                        }

                        Write-Host "Press any key to exit..." -ForegroundColor Gray
                        $null = [Console]::ReadKey($true)
                        exit
                }
        }
}