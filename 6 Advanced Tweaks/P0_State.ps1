# SCRIPT RUN AS ADMIN
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]"Administrator")) {
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$Host.UI.RawUI.WindowTitle = "NVIDIA P0 State Configuration (Administrator)"
$Host.UI.RawUI.BackgroundColor = "Black"
$Host.PrivateData.ProgressBackgroundColor = "Black"
$Host.PrivateData.ProgressForegroundColor = "White"

while ($true) {
    Clear-Host
    Write-Host "=========================="
    Write-Host "NVIDIA P0 State"
    Write-Host "=========================="
    Write-Host "Always Force Max Boost Clock`n"
    Write-Host "1. On (Recommended)"
    Write-Host "2. Default"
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
            Write-Host "P0 State: On..." -ForegroundColor Cyan

            $basePath = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}"
            $subkeys = Get-ChildItem -Path $basePath -Force -ErrorAction SilentlyContinue
            
            foreach ($key in $subkeys) {
                if ($key.Name -match '\\\d{4}$') {
                    # enable p0 state
                    Set-ItemProperty -Path $key.PSPath -Name "DisableDynamicPstate" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                    
                    # show regedit value
                    Get-ItemProperty -Path $key.PSPath -Name 'DisableDynamicPstate'
                }
            }

            Write-Host "`nPress any key to exit..." -ForegroundColor Gray
            $null = [Console]::ReadKey($true)
            exit
        }
        '2' {
            Clear-Host
            Write-Host "P0 State: Default..." -ForegroundColor Cyan

            $basePath = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}"
            $subkeys = Get-ChildItem -Path $basePath -Force -ErrorAction SilentlyContinue
            
            foreach ($key in $subkeys) {
                if ($key.Name -match '\\\d{4}$') {
                    # disable p0 state
                    Set-ItemProperty -Path $key.PSPath -Name "DisableDynamicPstate" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                    
                    # show regedit value
                    Get-ItemProperty -Path $key.PSPath -Name 'DisableDynamicPstate'
                }
            }

            Write-Host "`nPress any key to exit..." -ForegroundColor Gray
            $null = [Console]::ReadKey($true)
            exit
        }
    }
}