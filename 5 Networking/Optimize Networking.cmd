@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Optimize Networking

:: Check for Administrator privileges
fltmc >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
cd /d "%~dp0"

:: Define backup file name specific to this script
set "BACKUP_FILE=%~dp0Backup\NetworkingBackup.reg"

:menu
cls
echo =====================================
echo Optimize Networking
echo =====================================
echo.
echo 1. Apply Networking Tweaks (Recommended)
echo 2. Restore Default Settings
echo 0. Exit
echo.

choice /c 120 /n /m "Select Option: "
set "choiceErr=!errorlevel!"

if !choiceErr! equ 1 goto apply
if !choiceErr! equ 2 goto restore
if !choiceErr! equ 3 exit /b

goto menu

:apply
cls
echo =====================================
echo Applying Networking Tweaks...
echo =====================================
echo.

if not exist "%~dp0Backup" mkdir "%~dp0Backup"

:: Mandatory Backup
if not exist "!BACKUP_FILE!" (
    echo Creating backup before applying...
    set "psScript=%temp%\backup_net.ps1"
    (
    echo $ErrorActionPreference='SilentlyContinue'
    echo $out='!BACKUP_FILE!'
    echo Set-Content -Path $out -Value "Windows Registry Editor Version 5.00`r`n" -Encoding Unicode
    echo $keys = @^(
    echo 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    echo 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\ServiceProvider'
    echo 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters'
    echo 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\Psched'
    echo 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\QoS'
    echo 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
    echo 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
    echo 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters'
    echo ^)
    echo foreach^($k in $keys^) {
    echo   $tmp="$out.tmp"
    echo   ^& reg.exe export "$k" "$tmp" /y *^>$null
    echo   if^(Test-Path $tmp^) {
    echo     ^(Get-Content $tmp ^| Select-Object -Skip 1^) ^| Out-File -Append -FilePath $out -Encoding Unicode
    echo     Remove-Item $tmp
    echo   }
    echo }
    ) > "!psScript!"
    powershell -NoProfile -ExecutionPolicy Bypass -File "!psScript!"
    del "!psScript!"
    
    echo Backup created at Backup\NetworkingBackup.reg
    echo.
) else (
    echo Backup already exists. Skipping backup.
    echo.
)

echo Applying Native Networking Tweaks (PowerShell)...
set "psNetScript=%temp%\apply_net.ps1"
(
echo $ErrorActionPreference = 'SilentlyContinue'
echo Write-Host " - Applying General Settings..."
echo Set-NetTCPSetting -SettingName InternetCustom -AutoTuningLevelLocal Normal
echo Set-NetTCPSetting -SettingName InternetCustom -ScalingHeuristics Disabled
echo Set-NetTCPSetting -SettingName InternetCustom -CongestionProvider CTCP
echo Set-NetTCPSetting -SettingName InternetCustom -EcnCapability Disabled
echo Set-NetTCPSetting -SettingName InternetCustom -Timestamps Disabled
echo Set-NetOffloadGlobalSetting -ReceiveSegmentCoalescing Disabled
echo Set-NetOffloadGlobalSetting -ReceiveSideScaling Enabled
echo Set-NetOffloadGlobalSetting -Chimney Disabled
echo Set-NetIPv4Protocol -DefaultHopLimit 64
echo Set-NetIPv6Protocol -DefaultHopLimit 64
echo.
echo Write-Host " - Applying Per-Adapter Settings (MTU, RSS, LSO, Nagle's)..."
echo $adapters = Get-NetAdapter -Physical
echo foreach^($adapter in $adapters^) {
echo     Write-Host "   -^> Configuring adapter: $($adapter.Name)"
echo     Set-NetIPInterface -InterfaceAlias $adapter.Name -NlMtuBytes 1500 -AddressFamily IPv4
echo     Set-NetIPInterface -InterfaceAlias $adapter.Name -NlMtuBytes 1500 -AddressFamily IPv6
echo     Enable-NetAdapterRss -Name $adapter.Name
echo     Disable-NetAdapterRsc -Name $adapter.Name
echo     Enable-NetAdapterChecksumOffload -Name $adapter.Name -IpIPv4 -TcpIPv4 -TcpIPv6 -UdpIPv4 -UdpIPv6
echo     Enable-NetAdapterLso -Name $adapter.Name -IPv4 -IPv6
echo     $guid = $adapter.InterfaceGuid
echo     $regPath = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$guid"
echo     if^(Test-Path $regPath^) {
echo         Set-ItemProperty -Path $regPath -Name "TcpAckFrequency" -Value 1 -Type DWord
echo         Set-ItemProperty -Path $regPath -Name "TCPNoDelay" -Value 1 -Type DWord
echo         Set-ItemProperty -Path $regPath -Name "TcpDelAckTicks" -Value 0 -Type DWord
echo     }
echo }
) > "!psNetScript!"
powershell -NoProfile -ExecutionPolicy Bypass -File "!psNetScript!"
del "!psNetScript!"

echo.
echo Applying Advanced Settings (Registry)...
:: Internet Explorer Optimization
reg add "HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings" /v "MaxConnectionsPer1_0Server" /t REG_DWORD /d 10 /f >nul
reg add "HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings" /v "MaxConnectionsPerServer" /t REG_DWORD /d 10 /f >nul

:: Host Resolution Priority
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\ServiceProvider" /v "LocalPriority" /t REG_DWORD /d 4 /f >nul
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\ServiceProvider" /v "HostsPriority" /t REG_DWORD /d 5 /f >nul
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\ServiceProvider" /v "DnsPriority" /t REG_DWORD /d 6 /f >nul
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\ServiceProvider" /v "NetbtPriority" /t REG_DWORD /d 7 /f >nul

:: Retransmissions & Dynamic Port Allocation
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters" /v "MaxSYNRetransmissions" /t REG_DWORD /d 2 /f >nul
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters" /v "NonSackRttResiliency" /t REG_DWORD /d 0 /f >nul
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters" /v "InitialRTO" /t REG_DWORD /d 2000 /f >nul
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters" /v "MinRTO" /t REG_DWORD /d 300 /f >nul
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters" /v "MaxUserPort" /t REG_DWORD /d 65534 /f >nul
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters" /v "TcpTimedWaitDelay" /t REG_DWORD /d 30 /f >nul

:: Type/Quality of Service
reg add "HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\Psched" /v "NonBestEffortLimit" /t REG_DWORD /d 0 /f >nul
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Tcpip\QoS" /v "Do not use NLA" /t REG_SZ /d "1" /f >nul

:: Gaming Tweak - Network Throttling Index
reg add "HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" /v "NetworkThrottlingIndex" /t REG_DWORD /d 4294967295 /f >nul
reg add "HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" /v "SystemResponsiveness" /t REG_DWORD /d 10 /f >nul

:: Network Memory Allocation
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management" /v "LargeSystemCache" /t REG_DWORD /d 0 /f >nul
reg add "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters" /v "Size" /t REG_DWORD /d 1 /f >nul

echo.
echo ======================
echo Tweaks applied successfully!
echo ======================
pause
exit /b

:restore
cls
echo =====================================
echo Restoring Default Settings...
echo =====================================
echo.

if not exist "!BACKUP_FILE!" (
    echo No backup found! Please apply the tweaks first to create a backup.
    echo.
    pause
    goto menu
)

echo Restoring Registry Backup...
reg import "!BACKUP_FILE!" >nul 2>&1

echo.
echo Restoring General TCP/IP Settings to Windows Default...
set "psNetScript=%temp%\restore_net.ps1"
(
echo $ErrorActionPreference = 'SilentlyContinue'
echo Set-NetTCPSetting -SettingName InternetCustom -AutoTuningLevelLocal Normal
echo Set-NetTCPSetting -SettingName InternetCustom -ScalingHeuristics Disabled
echo Set-NetTCPSetting -SettingName InternetCustom -CongestionProvider CUBIC
echo Set-NetTCPSetting -SettingName InternetCustom -EcnCapability Disabled
echo Set-NetTCPSetting -SettingName InternetCustom -Timestamps Disabled
echo Set-NetOffloadGlobalSetting -ReceiveSegmentCoalescing Enabled
echo Set-NetOffloadGlobalSetting -ReceiveSideScaling Enabled
echo Set-NetOffloadGlobalSetting -Chimney Disabled
echo Set-NetIPv4Protocol -DefaultHopLimit 128
echo Set-NetIPv6Protocol -DefaultHopLimit 128
) > "!psNetScript!"
powershell -NoProfile -ExecutionPolicy Bypass -File "!psNetScript!"
del "!psNetScript!"

echo.
echo ======================
echo Restore complete!
echo ======================
pause
exit /b
