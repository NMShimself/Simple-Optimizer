::.NOTES
::    Author         : NMShimself a.k.a NMS @NMShimself
::    GitHub         : https://github.com/NMShimself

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
set "manualSelection="
cls
echo =====================================
echo System Maintenance
echo =====================================
echo.
echo 1. Run System Cleanup (Recommended)
echo 4. Manual (Choose Cleanup Steps)
echo 0. Exit
echo.

choice /c 104 /n /m "Select Option: "
set "choiceErr=!errorlevel!"

if !choiceErr! equ 1 goto clean
if !choiceErr! equ 2 exit /b
if !choiceErr! equ 3 (
	set "manualSelection=1"
	goto clean
)

goto menu

:clean
cls
echo =====================================
echo Running System Cleanup...
echo =====================================
echo.

call :RunStep CleanUserTemp "Clean user temporary files?"
call :RunStep CleanWindowsTemp "Clean Windows temporary files?"
call :RunStep CleanPrefetch "Clean Windows Prefetch?"
call :RunStep CleanUpdateCache "Clean the Windows Update download cache?"
call :RunStep FlushDns "Flush the DNS cache?"
call :RunStep ClearEventLogs "Permanently clear Windows event logs?"

echo.
echo ======================
echo Cleanup complete!
echo ======================
pause
exit /b

:RunStep
if defined manualSelection (
	choice /c YN /n /m "%~2 (Y/N): "
	if !errorlevel! neq 1 (
		echo Skipped.
		echo.
		exit /b 0
	)
)
call :%~1
exit /b

:CleanUserTemp
echo Cleaning user temporary files...
call :EmptyFolder "%TEMP%"
exit /b

:CleanWindowsTemp
echo Cleaning Windows temporary files...
call :EmptyFolder "C:\Windows\Temp"
exit /b

:: Delete everything inside a folder, but never the folder itself (keeps its permissions)
:EmptyFolder
setlocal DisableDelayedExpansion
if "%~1"=="" exit /b 1
if not exist "%~1\" exit /b 1
del /f /q /a "%~1\*" >nul 2>&1
for /f "eol=: delims=" %%D in ('dir /b /ad "%~1" 2^>nul') do rd /s /q "%~1\%%D" >nul 2>&1
exit /b 0

:CleanPrefetch
echo Cleaning Windows Prefetch...
del /q /f /s "C:\Windows\Prefetch\*" >nul 2>&1
exit /b

:CleanUpdateCache
echo Cleaning SoftwareDistribution (Windows Update Cache)...
net stop wuauserv >nul 2>&1
del /q /f /s "C:\Windows\SoftwareDistribution\Download\*" >nul 2>&1
net start wuauserv >nul 2>&1
exit /b

:FlushDns
echo Flushing DNS Cache...
ipconfig /flushdns >nul 2>&1
exit /b

:ClearEventLogs
echo Clearing Event Logs (this may take a moment)...
for /F "tokens=*" %%1 in ('wevtutil.exe el') do wevtutil.exe cl "%%1" >nul 2>&1
exit /b
