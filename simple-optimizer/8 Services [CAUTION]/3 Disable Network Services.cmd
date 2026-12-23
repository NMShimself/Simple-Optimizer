::.NOTES
::    Author         : NMShimself a.k.a NMS @NMShimself
::    GitHub         : https://github.com/NMShimself

@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Disable Network Services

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
echo Disable Network Services
echo =========================
echo.
echo 1. Disable Network Services (CAUTION!)
echo 2. Set Network Services to default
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

:: Disable Network Services
:disable
cls
if defined manualSelection echo Manual and Disabled also stop the service, Automatic also starts it.
if not defined manualSelection echo Setting selected network services to Manual...
echo.
call :SetService "LanmanWorkstation" "demand" "Manual" "Automatic"
call :SetService "LanmanServer" "demand" "Manual" "Automatic"
call :SetService "DusmSvc" "demand" "Manual" "Automatic"
call :SetService "TrkWks" "demand" "Manual" "Automatic"

echo ======================
echo Done.
echo ======================
pause
exit /b

:: Set Network Services to default
:default
cls
echo Resetting network services to default startup values...
echo.
call :SetServiceAuto "LanmanServer"
call :SetServiceAuto "LanmanWorkstation"
call :SetServiceAuto "DusmSvc"
call :SetServiceAuto "TrkWks"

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
	call :ChooseStartup "%~3" "%~4"
	if not defined startup (
		echo Unchanged.
		echo.
		exit /b 0
	)
) else (
	echo [%svc%]
)

if not "!startup:~-4!"=="auto" sc stop "%svc%" >nul 2>&1
sc config "%svc%" start= !startup! >nul 2>&1
if !errorlevel! neq 0 (
	echo Failed to change startup type.
) else (
	echo Set to !label!.
	if "!startup:~-4!"=="auto" sc start "%svc%" >nul 2>&1
)
echo.
exit /b 0

:ChooseStartup
set "key=HKLM\SYSTEM\CurrentControlSet\Services\%svc%"
set "startValue="
set "delayed="
for /f "tokens=3" %%A in ('reg query "%key%" /v Start 2^>nul ^| find "REG_DWORD"') do set "startValue=%%A"
for /f "tokens=3" %%A in ('reg query "%key%" /v DelayedAutostart 2^>nul ^| find "REG_DWORD"') do set "delayed=%%A"

set "current=Unknown"
if "!startValue!"=="0x2" set "current=Automatic"
if "!startValue!"=="0x2" if "!delayed!"=="0x1" set "current=Automatic (Delayed)"
if "!startValue!"=="0x3" set "current=Manual"
if "!startValue!"=="0x4" set "current=Disabled"

echo [%svc%]  Current: !current! ^| Recommended: %~1 ^| Default: %~2
echo 1. Automatic  2. Automatic (Delayed)  3. Manual  4. Disabled  S. Skip
choice /c 1234S /n /m "Select Option: "
set "pick=!errorlevel!"

set "startup="
if !pick! equ 1 set "startup=auto" & set "label=Automatic"
if !pick! equ 2 set "startup=delayed-auto" & set "label=Automatic (Delayed)"
if !pick! equ 3 set "startup=demand" & set "label=Manual"
if !pick! equ 4 set "startup=disabled" & set "label=Disabled"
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