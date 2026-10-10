<# :
@echo off
setlocal DisableDelayedExpansion
title Performance Options

:: Check for Administrator privileges
fltmc >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
cd /d "%~dp0"

:: Run PowerShell payload
set "__APP=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Command -ScriptBlock ([ScriptBlock]::Create([IO.File]::ReadAllText($env:__APP)))"
exit /b %errorlevel%
#>

$ErrorActionPreference = 'Stop'
$Host.UI.RawUI.WindowTitle = 'Performance Options'

$flags = 0x03
$desktop = 'HKCU:\Control Panel\Desktop'
$windowMetrics = 'HKCU:\Control Panel\Desktop\WindowMetrics'
$advanced = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
$dwm = 'HKCU:\Software\Microsoft\Windows\DWM'
$visualEffects = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'

function ToInt($Value) {
    if ([bool]$Value) { return 1 }
    return 0
}

function Set-DwordValue([string]$Path, [string]$Name, [int]$Value) {
    if (-not (Test-Path -Path $Path)) {
        New-Item -Path $Path -Force | Out-Null
    }
    New-ItemProperty -Path $Path -Name $Name -PropertyType DWord -Value $Value -Force | Out-Null
}

function Set-StringValue([string]$Path, [string]$Name, [string]$Value) {
    if (-not (Test-Path -Path $Path)) {
        New-Item -Path $Path -Force | Out-Null
    }
    New-ItemProperty -Path $Path -Name $Name -PropertyType String -Value $Value -Force | Out-Null
}

$presets = [ordered]@{
    '1' = @{
        Name = 'Default'
        AnimateControls = $true
        AnimateWindows = $true
        TaskbarAnimations = $true
        Peek = $true
        MenuAnimation = $true
        TooltipAnimation = $true
        SelectionFade = $true
        SaveTaskbarThumbnails = $false
        CursorShadow = $false
        WindowShadow = $false
        ShowThumbnails = $true
        TranslucentSelection = $true
        DragFullWindows = $true
        ComboBoxAnimation = $true
        FontSmoothing = $true
        ListBoxSmoothScrolling = $true
        IconLabelShadow = $true
    }
    '2' = @{
        Name = 'Balanced'
        AnimateControls = $true
        AnimateWindows = $true
        TaskbarAnimations = $true
        Peek = $false
        MenuAnimation = $true
        TooltipAnimation = $true
        SelectionFade = $true
        SaveTaskbarThumbnails = $false
        CursorShadow = $false
        WindowShadow = $false
        ShowThumbnails = $true
        TranslucentSelection = $false
        DragFullWindows = $true
        ComboBoxAnimation = $true
        FontSmoothing = $true
        ListBoxSmoothScrolling = $true
        IconLabelShadow = $true
    }
    '3' = @{
        Name = 'Optimized'
        AnimateControls = $false
        AnimateWindows = $false
        TaskbarAnimations = $true
        Peek = $false
        MenuAnimation = $false
        TooltipAnimation = $false
        SelectionFade = $false
        SaveTaskbarThumbnails = $true
        CursorShadow = $false
        WindowShadow = $false
        ShowThumbnails = $true
        TranslucentSelection = $false
        DragFullWindows = $true
        ComboBoxAnimation = $false
        FontSmoothing = $true
        ListBoxSmoothScrolling = $false
        IconLabelShadow = $false
    }
}

$script:csharpCompiled = $false

function Apply-Preset([hashtable]$Preset) {
    if (-not $script:csharpCompiled) {
        Write-Host "Initializing native libraries (this might take a second)..." -ForegroundColor Yellow
        $signature = @'
using System;
using System.Runtime.InteropServices;

public static class VisualEffectsNative
{
    [StructLayout(LayoutKind.Sequential)]
    public struct ANIMATIONINFO
    {
        public uint cbSize;
        public int iMinAnimate;
    }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool SystemParametersInfo(uint uiAction, uint uiParam, IntPtr pvParam, uint fWinIni);

    [DllImport("user32.dll", SetLastError = true, EntryPoint = "SystemParametersInfo")]
    private static extern bool SystemParametersInfoAnimation(uint uiAction, uint uiParam, ref ANIMATIONINFO pvParam, uint fWinIni);

    public static bool SetBoolParam(uint action, bool enabled, uint flags)
    {
        return SystemParametersInfo(action, 0, enabled ? new IntPtr(1) : IntPtr.Zero, flags);
    }

    public static bool SetUIntParam(uint action, bool enabled, uint flags)
    {
        return SystemParametersInfo(action, enabled ? 1u : 0u, IntPtr.Zero, flags);
    }

    public static bool SetAnimation(bool enabled, uint flags)
    {
        ANIMATIONINFO info = new ANIMATIONINFO();
        info.cbSize = (uint)Marshal.SizeOf(typeof(ANIMATIONINFO));
        info.iMinAnimate = enabled ? 1 : 0;
        return SystemParametersInfoAnimation(0x0049, info.cbSize, ref info, flags);
    }
}
'@
        Add-Type $signature
        $script:csharpCompiled = $true
    }

    Set-DwordValue $visualEffects 'VisualFXSetting' 3

    [VisualEffectsNative]::SetBoolParam(0x1043, [bool]$Preset['AnimateControls'], $flags) | Out-Null
    [VisualEffectsNative]::SetAnimation([bool]$Preset['AnimateWindows'], $flags) | Out-Null
    Set-StringValue $windowMetrics 'MinAnimate' "$(ToInt ([bool]$Preset['AnimateWindows']))"

    Set-DwordValue $advanced 'TaskbarAnimations' (ToInt $Preset['TaskbarAnimations'])
    Set-DwordValue $dwm 'EnableAeroPeek' (ToInt $Preset['Peek'])
    Set-DwordValue $advanced 'DisablePreviewDesktop' $(if ([bool]$Preset['Peek']) { 0 } else { 1 })

    [VisualEffectsNative]::SetBoolParam(0x1003, [bool]$Preset['MenuAnimation'], $flags) | Out-Null
    [VisualEffectsNative]::SetBoolParam(0x1013, [bool]$Preset['MenuAnimation'], $flags) | Out-Null
    [VisualEffectsNative]::SetBoolParam(0x1017, [bool]$Preset['TooltipAnimation'], $flags) | Out-Null
    [VisualEffectsNative]::SetBoolParam(0x1019, [bool]$Preset['TooltipAnimation'], $flags) | Out-Null
    [VisualEffectsNative]::SetBoolParam(0x1015, [bool]$Preset['SelectionFade'], $flags) | Out-Null

    Set-DwordValue $dwm 'AlwaysHibernateThumbnails' (ToInt $Preset['SaveTaskbarThumbnails'])
    [VisualEffectsNative]::SetBoolParam(0x101B, [bool]$Preset['CursorShadow'], $flags) | Out-Null
    [VisualEffectsNative]::SetBoolParam(0x1025, [bool]$Preset['WindowShadow'], $flags) | Out-Null
    Set-DwordValue $dwm 'EnableWindowShadow' (ToInt $Preset['WindowShadow'])

    $iconsOnly = 1
    if ([bool]$Preset['ShowThumbnails']) { $iconsOnly = 0 }
    Set-DwordValue $advanced 'IconsOnly' $iconsOnly
    Set-DwordValue $advanced 'ListviewAlphaSelect' (ToInt $Preset['TranslucentSelection'])

    [VisualEffectsNative]::SetUIntParam(0x0025, [bool]$Preset['DragFullWindows'], $flags) | Out-Null
    Set-StringValue $desktop 'DragFullWindows' "$(ToInt ([bool]$Preset['DragFullWindows']))"

    [VisualEffectsNative]::SetBoolParam(0x1005, [bool]$Preset['ComboBoxAnimation'], $flags) | Out-Null
    [VisualEffectsNative]::SetUIntParam(0x004B, [bool]$Preset['FontSmoothing'], $flags) | Out-Null
    $fontSmoothingValue = if ([bool]$Preset['FontSmoothing']) { 2 } else { 0 }
    Set-StringValue $desktop 'FontSmoothing' "$fontSmoothingValue"
    Set-DwordValue $desktop 'FontSmoothingType' $fontSmoothingValue

    [VisualEffectsNative]::SetBoolParam(0x1007, [bool]$Preset['ListBoxSmoothScrolling'], $flags) | Out-Null
    Set-DwordValue $advanced 'ListviewShadow' (ToInt $Preset['IconLabelShadow'])
}

while ($true) {
    Clear-Host
    Write-Host '=========================='
    Write-Host 'Performance Options'
    Write-Host '=========================='
    Write-Host ''
    Write-Host '1. Default'
    Write-Host '2. Balanced'
    Write-Host '3. Optimized'
    Write-Host '0. Exit'
    Write-Host ''
    Write-Host 'Select option: ' -NoNewline

    $choice = ''
    while ($true) {
        $keyInfo = [Console]::ReadKey($true)
        $choice = $keyInfo.KeyChar.ToString()
        if ($choice -match '^[0-3]$') {
            Write-Host $choice
            break
        }
    }

    if ($choice -eq '0') {
        exit 0
    }

    if (-not $presets.Contains($choice)) {
        continue
    }

    $preset = $presets[$choice]
    
    Write-Host ''
    Apply-Preset $preset

    Write-Host ''
    Write-Host "Applied: $($preset['Name'])" -ForegroundColor Green
    Write-Host ''
    
    Write-Host 'Restart Explorer now so the settings refresh? (Y/N): ' -NoNewline
    $restartExplorer = ''
    while ($true) {
        $keyInfo = [Console]::ReadKey($true)
        $restartExplorer = $keyInfo.KeyChar.ToString().ToUpper()
        # Accept Y, N, or J (for German Ja)
        if ($restartExplorer -match '^[YNJ]$') {
            Write-Host $restartExplorer
            break
        }
    }

    if ($restartExplorer -match '^[YJ]$') {
        Write-Host ''
        Write-Host 'Restarting Explorer...' -ForegroundColor Cyan
        Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
        Start-Process explorer.exe
    }

    Write-Host ''
    Write-Host 'Press any key to close...' -ForegroundColor Gray
    $null = [Console]::ReadKey($true)
    exit 0
}
