::.NOTES
::    Author         : NMShimself a.k.a NMS @NMShimself
::    GitHub         : https://github.com/NMShimself

@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Install Power Mode

:: Check for Administrator privileges
fltmc >nul 2>&1
if %errorlevel% neq 0 (
	powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
	exit /b
)
cd /d "%~dp0"

:menu
cls
echo ==========================
echo Power Modes
echo ==========================
echo.

set "count=0"
if exist "*.pow" (
	for %%F in (*.pow) do (
		set /a count+=1
		set "pow[!count!]=%%~fF"
		set "name[!count!]=%%~nF"
		echo !count!. %%~nF
	)
) else (
	echo No .pow files found in this folder.
)

echo.
echo U. Create and activate Ultimate Performance
echo 0. Exit
echo.

choice /c 0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ /n /m "Select option: "
set "choiceErr=!errorlevel!"

if !choiceErr! equ 31 (
	call :CreateUltimatePerformance
	exit /b
)
if !choiceErr! equ 1 exit /b

:: Convert errorlevel to the actual number pressed
set /a "choiceNum=choiceErr - 1"

if !choiceNum! LSS 1 goto menu
if !choiceNum! GTR %count% goto menu

set "selectedFile=!pow[%choiceNum%]!"
set "selectedName=!name[%choiceNum%]!"
call :ImportPowerPlan "!selectedFile!" "!selectedName!"
exit /b !errorlevel!

:GenerateGUID
set "HexChars=0123456789abcdef"
set "guidRaw="
for /L %%i in (1,1,32) do (
	set /a "idx=!random! & 15"
	for %%j in (!idx!) do set "guidRaw=!guidRaw!!HexChars:~%%j,1!"
)
set "guid=!guidRaw:~0,8!-!guidRaw:~8,4!-!guidRaw:~12,4!-!guidRaw:~16,4!-!guidRaw:~20,12!"
exit /b

:ImportPowerPlan
cls
set "file=%~1"
set "planName=%~2"

call :GenerateGUID

echo.
echo Importing "%planName%"...
powercfg /import "%file%" %guid%
set "powerError=!errorlevel!"
if !powerError! neq 0 (
	echo Import failed ^(powercfg exit code !powerError!^).
	echo.
	pause
	exit /b !powerError!
)

powercfg /setactive %guid%
set "powerError=!errorlevel!"
if !powerError! neq 0 (
	echo Imported, but activation failed ^(powercfg exit code !powerError!^).
	echo.
	pause
	exit /b !powerError!
)

powercfg /getactivescheme | findstr /i /l /c:"%guid%" >nul
if errorlevel 1 (
	echo Imported, but Windows did not report this plan as active.
	powercfg /getactivescheme
	echo.
	pause
	exit /b 1
)

echo Imported and activated: %planName%
echo.
pause
exit /b 0

:CreateUltimatePerformance
cls
call :GenerateGUID

echo.
echo Creating Ultimate Performance...
powercfg /duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 %guid% >nul 2>&1
if !errorlevel! neq 0 (
	echo Could not create Ultimate Performance on this system.
	echo.
	pause
	exit /b
)

powercfg /changename %guid% "Ultimate Performance" "Ultimate Performance powerplan ~ Made by NMS" >nul 2>&1
powercfg /setactive %guid% >nul 2>&1
if !errorlevel! equ 0 (
	echo Ultimate Performance created and activated.
) else (
	echo Created, but activation failed.
)
echo.
pause
exit /b
