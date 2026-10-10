@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Allow Scripts

:: Check for Administrator privileges
fltmc >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
cd /d "%~dp0"

:menu
cls
echo =========================
echo Allow Scripts
echo =========================
echo.
echo 1. Scripts: On (Recommended)
echo 2. Scripts: Off
echo 0. Exit
echo.

choice /c 1234567890ABCDEFGHIJKLMNOPQRSTUVWXYZ /n /m "Select Option: "
set "choiceErr=!errorlevel!"

if !choiceErr! equ 1 goto A
if !choiceErr! equ 2 goto B
if !choiceErr! equ 10 exit /b

goto menu

:A
cls
:: allow double click powershell scripts
reg add "HKCR\Applications\powershell.exe\shell\open\command" /ve /t REG_SZ /d "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe -NoLogo -ExecutionPolicy unrestricted -File \"%%1\"" /f >nul 2>&1
:: allow powershell scripts
reg add "HKCU\SOFTWARE\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell" /v "ExecutionPolicy" /t REG_SZ /d "Unrestricted" /f >nul 2>&1
reg add "HKLM\SOFTWARE\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell" /v "ExecutionPolicy" /t REG_SZ /d "Unrestricted" /f >nul 2>&1
:: unblock all files in current directory
powershell -NoProfile -Command "Get-ChildItem -Path '%~dp0' -Recurse | Unblock-File"
echo Enabled Powershell Scripts and Unblocked Files
pause
exit /b

:B
cls
:: disallow double click powershell scripts
reg delete "HKCR\Applications\powershell.exe" /f >nul 2>&1
reg delete "HKCR\ps1_auto_file" /f >nul 2>&1
:: disallow powershell scripts
reg add "HKCU\SOFTWARE\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell" /v "ExecutionPolicy" /t REG_SZ /d "Restricted" /f >nul 2>&1
reg add "HKLM\SOFTWARE\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell" /v "ExecutionPolicy" /t REG_SZ /d "Restricted" /f >nul 2>&1
echo Disabled Powershell Scripts
pause
exit /b