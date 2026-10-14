**31/07/2026 V1.1:**

* Changed all .bat filed to .cmd files.
* Changed admin check of all .cmd files to be more robust.



* Recoded "Install Power mode.cmd" to be more efficient and faster.
* Recoded "Apply Performance Options.cmd" to be more efficient and faster.
* Recoded "Allow Scripts.cmd" to be more efficient, faster and more robust.
* Recoded all .ps1 files (Device\_Manager\_Settings, Disable\_Bitlocker, Memory\_Compression, MSI\_Mode, Network\_Adapter\_Settings, P0\_State) in the "6 Powershell Tweaks" folder to be more efficient, faster, more robust and added new features.
* Recoded "Disable Services.cmd" to be more efficient and robust, also added new menu option.
* Recoded "Disable Network Services.cmd" to be more efficient and robust, also added new menu option.
* Recoded "Disable AMD Services.cmd" to be more robust, also added new menu option.
* Recoded "Disable Logitech Services.cmd" to be more robust, also added new menu option.
* Recoded "Disable Razer Services.cmd" to be more robust, also added new menu option.



* Deleted "Backups" folder because it is no longer needed.



* Updated all "READ ME" files to be more in line with the reworked scripts.



**07/08/2026 V1.2:**

* Added EdgeWebView.ps1 as a powershell script to deactivate WebView on the system.



* Integrated a new blocking script in "Disable Services.cmd" for deactivating CrossDeviceResume on your system.



* Changed the name of some folders to be more accurate about their function.



* Updated the main "READ ME.txt" file.





**19/08/2026 V1.3:**

* Added the blocking of text and image generation in "Windows Settings.reg"
* Added the option "exit" in the "AllowScripts.cmd" script.
* Added the option to disable Services without CrossDeviceResume in the "Disable Services.cmd" script.



* Changed how the the script is checking \& asking for admin privileges in ALL ".cmd" files.
* Changed how the "EdgeWebView.ps1" script is checking \& asking for admin privileges.
* Changed the Service "Spooler" from DISABLED to DEMAND in the "Disable Services.cmd" script.



* Recoded all ".cmd" files in the "8 Services \[CAUTION]" folder to be more robust and efficient.



* Updated the "Install Power Mode.cmd" script to be more efficient.





**09/09/2026 V1.4:**

* Removed power saving deactivation through WMI from Device\_Manager\_Settings.ps1.

&#x09;- *Too many bugs occurred, like lagging mice etc.*





**28/09/2026 V1.5:**

* Changed the System tweaks in the "System tweaks" folder. From now on, you can change the registry with a .cmd file
\& added a mandatory backup option.
* Changed: Unified the Disable "Manufacturer" services intro one single .cmd file.



* Added an "Optimize Networking.cmd" in the "5 Networking" folder for an easier way of changing the settings.



**03/10/2026 V1.5.5:**

* Added a new Maintenance tweak



* Fixed some bugs



**04/10/2026 V1.5.6:**

* Removed USBHUB, USBHUB3 \& USBXHCI from "Device\_Manager\_Settings.ps1" because of Bugs

