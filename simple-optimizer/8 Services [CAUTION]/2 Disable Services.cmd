::.NOTES
::    Author         : NMShimself a.k.a NMS @NMShimself
::    GitHub         : https://github.com/NMShimself

@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Disable Services and CrossDeviceResume

:: Check for Administrator privileges
fltmc >nul 2>&1
if %errorlevel% neq 0 (
	powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
	exit /b
)
cd /d "%~dp0"

:: Dynamically find CrossDeviceResumeView.dll
set "CROSS_DEVICE_FILE="
for /d %%D in ("%SystemRoot%\SystemApps\MicrosoftWindows.Client.CBS_*") do (
	if exist "%%D\CrossDeviceResumeView.dll" (
		set "CROSS_DEVICE_FILE=%%D\CrossDeviceResumeView.dll"
	) else if exist "%%D\CrossDeviceResumeView.dll.bak" (
		set "CROSS_DEVICE_FILE=%%D\CrossDeviceResumeView.dll"
	)
)

:menu
set "manualSelection="
cls
echo =====================================
echo Disable Services and CrossDeviceResume
echo =====================================
echo.
echo 1. Disable Services (Recommended)
echo 2. Disable Services and CrossDeviceResume (CAUTION!)
echo 3. Set Services and CrossDeviceResume to default
echo 4. Manual (Choose Services)
echo 0. Exit
echo.

choice /c 1234567890ABCDEFGHIJKLMNOPQRSTUVWXYZ /n /m "Select Option: "
set "choiceErr=!errorlevel!"

if !choiceErr! equ 1 goto disable
if !choiceErr! equ 2 goto disable
if !choiceErr! equ 3 goto default
if !choiceErr! equ 4 (
	set "manualSelection=1"
	goto disable
)
if !choiceErr! equ 10 exit /b

goto menu

:: Disable services (option 2 additionally disables CrossDeviceResume; RMSVC=Radio management & flight mode; rdpbus=Remote desktop service; SessionEnv=Session Environment; Netlogon=Domain log on; DPS=Diagnostic Policy Service; Spooler=Print spooler; GameInputSvc=Game input service; Themes=Desktop themes;)
:disable
cls
if defined manualSelection echo Manual and Disabled also stop the service, Automatic also starts it.
if not defined manualSelection echo Applying service tweaks...
echo.
call :SetService "Themes" "disabled" "Disabled" "Automatic"
call :SetService "GameInputSvc" "disabled" "Disabled" "Manual"
call :SetService "DPS" "disabled" "Disabled" "Automatic"
call :SetService "RmSvc" "demand" "Manual" "Manual"
call :SetService "rdpbus" "disabled" "Disabled" "Manual"
call :SetService "SessionEnv" "disabled" "Disabled" "Manual"
call :SetService "Netlogon" "disabled" "Disabled" "Manual"
call :SetService "Spooler" "demand" "Manual" "Automatic"
call :SetService "edgeupdate" "demand" "Manual" "Automatic (Delayed)"
call :SetService "edgeupdatem" "demand" "Manual" "Manual"
if !choiceErr! equ 2 call :DisableCrossDeviceResume
if defined manualSelection call :ChooseCrossDeviceResume

echo ======================
echo Done.
echo ======================
pause
exit /b

:: Restore services and CrossDeviceResume to default
:default
cls
echo Resetting services and CrossDeviceResume to default...
echo.

call :RestoreService "Spooler" "auto" "Automatic"
call :RestoreService "edgeupdate" "delayed-auto" "Automatic Delayed"
call :RestoreService "edgeupdatem" "demand" "Manual"
call :RestoreService "Themes" "auto" "Automatic"
call :RestoreService "GameInputSvc" "demand" "Manual"
call :RestoreService "DPS" "auto" "Automatic"
call :RestoreService "RmSvc" "demand" "Manual"
call :RestoreService "rdpbus" "demand" "Manual"
call :RestoreService "SessionEnv" "demand" "Manual"
call :RestoreService "Netlogon" "demand" "Manual"
call :RestoreCrossDeviceResume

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
set "isDriver="
for /f "tokens=3" %%A in ('reg query "%key%" /v Start 2^>nul ^| find "REG_DWORD"') do set "startValue=%%A"
for /f "tokens=3" %%A in ('reg query "%key%" /v DelayedAutostart 2^>nul ^| find "REG_DWORD"') do set "delayed=%%A"
for /f "tokens=3" %%A in ('reg query "%key%" /v Type 2^>nul ^| find "REG_DWORD"') do if "%%A"=="0x1" set "isDriver=1"

set "current=Unknown"
if "!startValue!"=="0x2" set "current=Automatic"
if "!startValue!"=="0x2" if "!delayed!"=="0x1" set "current=Automatic (Delayed)"
if "!startValue!"=="0x3" set "current=Manual"
if "!startValue!"=="0x4" set "current=Disabled"

echo [%svc%]  Current: !current! ^| Recommended: %~1 ^| Default: %~2
if defined isDriver echo 1. Automatic  3. Manual  4. Disabled  S. Skip
if not defined isDriver echo 1. Automatic  2. Automatic (Delayed)  3. Manual  4. Disabled  S. Skip
:: Drivers do not support a delayed start
:AskStartup
choice /c 1234S /n /m "Select Option: "
set "pick=!errorlevel!"
if defined isDriver if !pick! equ 2 goto AskStartup

set "startup="
if !pick! equ 1 set "startup=auto" & set "label=Automatic"
if !pick! equ 2 set "startup=delayed-auto" & set "label=Automatic (Delayed)"
if !pick! equ 3 set "startup=demand" & set "label=Manual"
if !pick! equ 4 set "startup=disabled" & set "label=Disabled"
exit /b 0

:RestoreService
set "svc=%~1"
set "startup=%~2"
set "label=%~3"
sc query "%svc%" >nul 2>&1
if !errorlevel! neq 0 (
	echo [%svc%] Not found - skipped.
	echo.
	exit /b 0
)

echo [%svc%]
sc config "%svc%" start= %startup% >nul 2>&1
if !errorlevel! neq 0 (
	echo Failed to change startup type.
) else (
	echo Set to %label%.
	if not "%startup%"=="demand" sc start "%svc%" >nul 2>&1
)
echo.
exit /b 0

:ChooseCrossDeviceResume
choice /c 12S /n /m "[CrossDeviceResume]  1. Disable (CAUTION)  2. Default  S. Skip: "
set "pick=!errorlevel!"
if !pick! equ 1 call :DisableCrossDeviceResume
if !pick! equ 2 call :RestoreCrossDeviceResume
exit /b 0

:: Disable CrossDeviceResume
:DisableCrossDeviceResume
echo [CrossDeviceResume]

if "!CROSS_DEVICE_FILE!"=="" (
	echo Original directory not found - skipped.
	echo.
	exit /b 0
)

if exist "!CROSS_DEVICE_FILE!.bak" (
	if not exist "!CROSS_DEVICE_FILE!" (
		echo Already disabled - backup file found.
		echo.
		exit /b 0
	)
	echo Original and backup files both exist - deleting old backup.
	takeown /f "!CROSS_DEVICE_FILE!.bak" >nul 2>&1
	icacls "!CROSS_DEVICE_FILE!.bak" /grant "%username%":F >nul 2>&1
	del /f /q "!CROSS_DEVICE_FILE!.bak" >nul 2>&1
)

if not exist "!CROSS_DEVICE_FILE!" (
	echo Original file not found - skipped.
	echo.
	exit /b 0
)

echo Stopping related processes...
taskkill /f /im CrossDeviceResume.exe >nul 2>&1
taskkill /f /im StartMenuExperienceHost.exe >nul 2>&1

echo Adjusting file permissions...
takeown /f "!CROSS_DEVICE_FILE!" >nul 2>&1
icacls "!CROSS_DEVICE_FILE!" /grant "%username%":F >nul 2>&1

echo Renaming system DLL to .bak...
ren "!CROSS_DEVICE_FILE!" "CrossDeviceResumeView.dll.bak" >nul 2>&1
if !errorlevel! neq 0 (
	echo Failed to rename the system DLL.
	echo.
	exit /b 1
)
if not exist "!CROSS_DEVICE_FILE!.bak" (
	echo Backup file was not created.
	echo.
	exit /b 1
)

echo CrossDeviceResume disabled.
echo.
exit /b 0

:RestoreCrossDeviceResume
echo [CrossDeviceResume]

if "!CROSS_DEVICE_FILE!"=="" (
	echo Original directory not found - skipped.
	echo.
	exit /b 0
)

if exist "!CROSS_DEVICE_FILE!.bak" (
	if exist "!CROSS_DEVICE_FILE!" (
		echo Original and backup files both exist - nothing was overwritten.
		echo.
		exit /b 1
	)
	echo Restoring original system DLL...
	ren "!CROSS_DEVICE_FILE!.bak" "CrossDeviceResumeView.dll" >nul 2>&1
	if !errorlevel! neq 0 (
		echo Failed to restore the system DLL.
		echo.
		exit /b 1
	)
	if not exist "!CROSS_DEVICE_FILE!" (
		echo Restored file could not be found.
		echo.
		exit /b 1
	)
	echo CrossDeviceResume restored.
) else if exist "!CROSS_DEVICE_FILE!" (
	echo Already enabled - no backup file found.
) else (
	echo Neither original file nor backup was found.
)
echo.
exit /b 0

:exit
exit /b 0
