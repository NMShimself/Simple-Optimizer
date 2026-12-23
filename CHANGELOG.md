# Changelog

# V1.0.0 19/12/2026

### ADDED

- Added a "Manual" option to the services scripts, so now you can better decide what to deactivate.
- Added a "Manual" option to the maintenance script, so now you can better decide what to purge.

### CHANGED

- Got rid of all .ps1 files & converted them to .cmd for more consistency and ease of use.
- Changed the way backups are created and restored.
- The repo structure got changed a bit, so that it's easier to navigate.
- The version number got reverted back to V1.0 because of the public release.

### REMOVED

- Removed the "allow scripts.cmd" file because it's no longer needed.

### FIXED

- The "Ryzen 9 x3D V2.pow" import problem is now fixed.

# V1.2 23/12/2026

## Simple Optimizer

### ADDED

- Added the backup folders to .gitignore so no one can accidentally upload a backup folder.
- Added .cmd files to the CI workflow.
- Added a new "Manual" option to the "Optimize Networking.cmd" script.
- Added a new "CTT Tweaks.cmd" script that now directly applies the recommended changes.

### CHANGED

- The "Clean System.cmd" script now empties the "C:\Windows\Temp" folder instead of deleting and recreating it, because that resulted in folder permissions not being applied properly (whoops).
- Changed the following services to manual for the "Default" option in the "Disable Services.cmd" script, because they were wrongly set to automatic instead of the actual Windows defaults: edgeupdatem, RmSvc, Netlogon, SessionEnv, rdpbus & GameInputSvc.
- Changed the "edgeupdate" service to automatic (delayed) for the "Default" option in the "Disable Services.cmd" script, because automatic was the wrong Windows default setting.
- Removed all underscores from the "Advanced Tweaks" files to be more in line with the current naming of scripts.
- Renamed "P0 State.cmd" to "NVIDIA P0 State.cmd" to make it clearer that the tweak is for NVIDIA only & also added a check for an NVIDIA graphics card.
- Changed the RmSvc (Radio Management Service) in "Disable Services.cmd" to manual instead of disabled for the "Disable Services (Recommended)" option, because this service is required for Bluetooth, Cellular & Airplane mode.
- Changed the registry key in the "Windows Settings.cmd" script from "ControlSet001" to "CurrentControlSet" for better reliability.
- Changed the way you can manually set the services in the scripts of the "Services" folder, so that you have more control over each service.
- Renamed the "optimizer" folder in the repo to "simple-optimizer" to make it clearer which optimizer is meant.
- Updated the NVIDIA App reference pictures.

### REMOVED

- Removed the "ServiceProvider" values from the "System Optimization.cmd" script & the "SystemProfile" values from the "Optimize Networking.cmd" script, because they were duplicates.
- Removed the old original "winutil.cmd" script & the documentations in the "7 CTT Winutil debloat" folder, because they're no longer necessary.

### FIXED

- Fixed the "Disable BitLocker.cmd", "Memory Compression.cmd", "MSI Mode.cmd", "NVIDIA P0 State.cmd" & "Device Manager Settings.cmd" scripts not giving any errors when they should have.
- Fixed "MSI Mode.cmd", "NVIDIA P0 State.cmd" & "Device Manager Settings.cmd" not reverting to the correct values when set to Default.

## Instant Optimizer

### ADDED

- Added the Instant Optimizer! It's an automatic script that's applying the same changes as the Simple Optimizer, but without the hassle of opening each script manually. There is also a Manual option!
