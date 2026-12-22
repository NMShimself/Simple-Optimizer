# Changelog

## V1.0.0 19/12/2026

### ADDED

- Added a "Manual" option in the Services scripts, so now you can better decide what to deactivate.
- Added a "Manual" option in the Maintenance script, so now you can better decide what to purge.

### CHANGED

- Got rid of all .ps1 files & converted them to .cmd for more consistency and ease of use.
- Changed the way Backups are created and restored.
- The repo structure got changed a bit, so that it's easier to navigate.
- The version number got reverted back to V1.0 because of the public release.

### REMOVED

- Removed the "allow scripts.cmd" file because it's no longer needed.

### FIXED

- The "Ryzen 9 x3D V2.pow" import problem is now fixed.

## V1.2 22/12/2026

### ADDED

- Added the Backup folders to .gitignore so no one can accidentally upload a backup folder.
- Added .cmd files to the CI workflow.
- Added a new "Manual" option in the "Optimize Networking.cmd" script.

### CHANGED

- The "Clean System.cmd" script is now emptying the "C:\Windows\Temp" folder instead of deleting and recreating it, which would result in Folder permissions not being applied properly (whoops).
- Changed the following Services to Manual for the "Default" Option in the "Disable Services.cmd" script, because they were wrongly set to Automatic instead of the actual Windows defaults: edgeupdatem, RmSvc, Netlogon, SessionEnv, rdpbus und GameInputSvc
- Changed the edgeupdate Service to Automatic (Delayed) for the "Default" Options in the "Disable Services.cmd" script, because it was the wrong Windows default setting.
- Removed all underscores from the "Advanced Tweaks" files to be more in line with the current naming of scripts.
- Renamed "P0 State.cmd" to "NVIDIA P0 State.cmd" to make more clear that the tweak is for NVIDIA only.
- Changed the RmSvc (Radio Management Service) in "Disable Services.cmd" to Manual instead of Disabled for the "Disable Services (Reccommended)" option, because this Service is required for Bluetooth, Cellular & Airplane mode.
- Changed the Key in the "Windows Settings.cmd" from "ControlSet001" to "CurrentControlSet" for better reliability.
- Changed the way you can manually set the services in the scripts of the "Services" folder, so that you have more control over each service.

### REMOVED

- Removed the "ServiceProvider" values from the "System Optimization.cmd" script & the "SystemProfile" values from the "Optimize Networking.cmd" script, because they were duplicates.

### FIXED

- Fixed the "Disable Bitlocker.cmd", "Memory Compression.cmd", "MSI Mode.cmd", "P0 State.cmd" & "Device Manager Settings.cmd" scripts not giving any errors when they should have.
- Fixed "MSI Mode.cmd" , "P0 State.cmd" & "Device Manager Settings.cmd" not reverting to correct values when set to Default.
