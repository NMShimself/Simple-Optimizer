# SCRIPT RUN AS ADMIN
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]"Administrator")) {
        Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
        exit
}

$Host.UI.RawUI.WindowTitle = "Memory Compression Settings (Administrator)"
$Host.UI.RawUI.BackgroundColor = "Black"
$Host.PrivateData.ProgressBackgroundColor = "Black"
$Host.PrivateData.ProgressForegroundColor = "White"

while ($true) {
        Clear-Host
        Write-Host "=========================="
        Write-Host "Memory Compression"
        Write-Host "=========================="
        Write-Host ""
        Write-Host "1. Memory Compression: Off (Recommended)"
        Write-Host "2. Memory Compression: Enable"
        Write-Host "3. Check Status"
        Write-Host "0. Exit"
        Write-Host ""
        Write-Host "Select option: " -NoNewline

        $choice = ''
        while ($true) {
                $keyInfo = [Console]::ReadKey($true)
                $choice = $keyInfo.KeyChar.ToString()
                if ($choice -match '^[0-3]$') {
                        Write-Host $choice
                        break
                }
        }

        switch ($choice) {
                '0' {
                        exit
                }
                '1' {
                        Clear-Host
                        Write-Host "Disabling Memory Compression..." -ForegroundColor Cyan

                        # disable memory compression
                        Disable-MMAgent -MemoryCompression -ErrorAction SilentlyContinue | Out-Null
            
                        Write-Host "Memory Compression is now disabled!" -ForegroundColor Green
                        Pause
                        exit
                }
                '2' {
                        Clear-Host
                        Write-Host "Enabling Memory Compression..." -ForegroundColor Cyan
            
                        # enable memory compression
                        Enable-MMAgent -MemoryCompression -ErrorAction SilentlyContinue | Out-Null
            
                        Write-Host "Memory Compression is now enabled!" -ForegroundColor Green
                        Pause
                        exit
                }
                '3' {
                        Clear-Host
                        Write-Host "SETTINGS MAY TAKE A WHILE TO INITIALIZE AFTER REBOOT" -ForegroundColor Yellow
                        Write-Host "WAIT A SHORT PERIOD BEFORE CHECKING`n" -ForegroundColor Yellow
            
                        # show mmagent
                        Get-MMAgent
            
                        Write-Host "`nPress any key to return to the menu..." -ForegroundColor Gray
                        $null = [Console]::ReadKey($true)
                }
        }
}