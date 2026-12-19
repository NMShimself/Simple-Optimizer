::.NOTES
::    Author         : NMShimself a.k.a NMS @NMShimself
::    GitHub         : https://github.com/NMShimself

@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Disable Common Manufacturer Services

:: Check for Administrator privileges
fltmc >nul 2>&1
if %errorlevel% neq 0 (
	powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
	exit /b
)
cd /d "%~dp0"

:menu
set "manualSelection="
cls
echo =========================
echo Disable Common Manufacturer Services
echo =========================
echo.
echo 1. Disable Common Manufacturer Services (Recommended)
echo 2. Set Common Manufacturer Services to default
echo 3. Manual (Choose Services)
echo 0. Exit
echo.

choice /c 1234567890ABCDEFGHIJKLMNOPQRSTUVWXYZ /n /m "Select Option: "
set "choiceErr=!errorlevel!"

if !choiceErr! equ 1 goto disable
if !choiceErr! equ 2 goto default
if !choiceErr! equ 3 (
	set "manualSelection=1"
	goto disable
)
if !choiceErr! equ 10 exit /b

goto menu

:: Disable Common Manufacturer Services
:disable
cls
echo Setting Common Manufacturer Services to Manual...
echo.
call :SetService "AMD Crash Defender Service" "demand" "Manual"
call :SetService "AMD External Events Utility" "demand" "Manual"
call :SetService "LGHUBUpdaterService" "demand" "Manual"
call :SetService "logi_lamparray_service" "demand" "Manual"
call :SetService "Razer Elevation Service" "demand" "Manual"
call :SetService "Razer Game Manager Service 3" "demand" "Manual"

echo ======================
echo Done.
echo ======================
pause
exit /b

:: Set Common Manufacturer Services to default
:default
cls
echo Resetting Common Manufacturer Services to default startup values...
echo.
call :SetServiceAuto "AMD Crash Defender Service"
call :SetServiceAuto "AMD External Events Utility"
call :SetServiceAuto "LGHUBUpdaterService"
call :SetServiceAuto "logi_lamparray_service"
call :SetServiceAuto "Razer Elevation Service"
call :SetServiceAuto "Razer Game Manager Service 3"

echo ======================
echo Rollback complete.
echo ======================
pause
exit /b

:SetService
set "svc=%~1"
set "startup=%~2"
set "label=%~3"
sc query "%svc%" >nul 2>&1
if !errorlevel! neq 0 (
	echo [%svc%] Not found - skipped.
	echo.
	exit /b 0
)

if defined manualSelection (
	choice /c YN /n /m "Stop %svc% and set startup to %label%? (Y/N): "
	if !errorlevel! neq 1 (
		echo [%svc%] Unchanged.
		echo.
		exit /b 0
	)
)

echo [%svc%]
sc stop "%svc%" >nul 2>&1
sc config "%svc%" start= %startup% >nul 2>&1
if !errorlevel! neq 0 (
	echo Failed to change startup type.
) else (
	echo Set to %label%.
)
echo.
exit /b 0

:SetServiceAuto
set "svc=%~1"
sc query "%svc%" >nul 2>&1
if !errorlevel! neq 0 (
	echo [%svc%] Not found - skipped.
	echo.
	exit /b 0
)

echo [%svc%]
sc config "%svc%" start= auto >nul 2>&1
if !errorlevel! neq 0 (
	echo Failed to change startup type.
) else (
	echo Set to Automatic.
	sc start "%svc%" >nul 2>&1
)
echo.
exit /b 0

:exit
exit /b 0