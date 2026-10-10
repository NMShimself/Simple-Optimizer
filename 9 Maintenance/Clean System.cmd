@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Clean System

:: Check for Administrator privileges
fltmc >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
cd /d "%~dp0"

:menu
cls
echo =====================================
echo System Maintenance
echo =====================================
echo.
echo 1. Run System Cleanup (Recommended)
echo 0. Exit
echo.

choice /c 10 /n /m "Select Option: "
set "choiceErr=!errorlevel!"

if !choiceErr! equ 1 goto clean
if !choiceErr! equ 2 exit /b

goto menu

:clean
cls
echo =====================================
echo Running System Cleanup...
echo =====================================
echo.

echo Cleaning temporary files...
del /q /f /s "%TEMP%\*" >nul 2>&1
rd /s /q "%TEMP%" >nul 2>&1
mkdir "%TEMP%" >nul 2>&1

del /q /f /s "C:\Windows\Temp\*" >nul 2>&1
rd /s /q "C:\Windows\Temp" >nul 2>&1
mkdir "C:\Windows\Temp" >nul 2>&1

echo Cleaning Windows Prefetch...
del /q /f /s "C:\Windows\Prefetch\*" >nul 2>&1

echo Cleaning SoftwareDistribution (Windows Update Cache)...
net stop wuauserv >nul 2>&1
del /q /f /s "C:\Windows\SoftwareDistribution\Download\*" >nul 2>&1
net start wuauserv >nul 2>&1

echo Flushing DNS Cache...
ipconfig /flushdns >nul 2>&1

echo Clearing Event Logs (this may take a moment)...
for /F "tokens=*" %%1 in ('wevtutil.exe el') do wevtutil.exe cl "%%1" >nul 2>&1

echo.
echo ======================
echo Cleanup complete!
echo ======================
pause
exit /b
