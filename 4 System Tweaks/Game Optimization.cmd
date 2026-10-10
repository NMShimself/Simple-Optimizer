@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Game Optimization

:: Check for Administrator privileges
fltmc >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
cd /d "%~dp0"

:: Define backup file name specific to this script
set "BACKUP_FILE=%~dp0Backup\Game Optimization.reg"

:menu
cls
echo =====================================
echo Game Optimization
echo =====================================
echo.
echo 1. Apply Tweaks (Recommended)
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
echo Applying Game Optimization...
echo =====================================
echo.

if not exist "%~dp0Backup" mkdir "%~dp0Backup"

:: Mandatory Backup
if not exist "!BACKUP_FILE!" (
    echo Creating backup before applying...
    set "psScript=%temp%\backup_tweaks.ps1"
    (
    echo $ErrorActionPreference='SilentlyContinue'
    echo $out='!BACKUP_FILE!'
    echo Set-Content -Path $out -Value "Windows Registry Editor Version 5.00`r`n" -Encoding Unicode
    echo $keys = @^(
    echo 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'
    echo ^)
    echo foreach^($k in $keys^) {
    echo   $tmp="$out.tmp"
    echo   ^& reg.exe export "$k" "$tmp" /y *^>$null
    echo   if^(Test-Path $tmp^) {
    echo     ^(Get-Content $tmp ^| Select-Object -Skip 1^) ^| Out-File -Append -FilePath $out -Encoding Unicode
    echo     Remove-Item $tmp
    echo }
    echo }
    ) > "!psScript!"
    powershell -NoProfile -ExecutionPolicy Bypass -File "!psScript!"
    del "!psScript!"
    
    echo Backup created at Backup\Game Optimization.reg
    echo.
) else (
    echo Backup already exists. Skipping backup.
    echo.
)

echo Applying tweaks...
reg add "HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" /v "GPU Priority" /t REG_DWORD /d 8 /f >nul
reg add "HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" /v "Priority" /t REG_DWORD /d 6 /f >nul
reg add "HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" /v "Scheduling Category" /t REG_SZ /d "High" /f >nul
reg add "HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games" /v "SFIO Priority" /t REG_SZ /d "High" /f >nul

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

echo Restoring from Backup...
reg import "!BACKUP_FILE!" >nul 2>&1

echo.
echo ======================
echo Restore complete!
echo ======================
pause
exit /b
