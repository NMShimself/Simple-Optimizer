# Simple Optimizer V.1.5.6

This is a Windows 11 Optimizer that's meant to increase performance by getting rid of bloat and cpu overhead. Everything is reversable.



CAUTION — READ BEFORE DOING ANYTHING.



I am not responsible for any damage, problems, or instability caused by these changes. You are doing everything at your own risk.



This setup is designed to improve performance, reduce latency, and remove unnecessary Windows overhead. The steps are organized in the same order as the numbered folders.



Please read the "READ ME" files in the folders before changing any service or registry setting.

Use the included reference pictures whenever a folder contains a settings example.



Before applying the actual tweaks, please complete the steps below first:



=====================================================================================================================================



BIOS:

\- Update your BIOS.

\- Enable EXPO / XMP if your system supports it.

\- Enable Resizable BAR.

\- For VALORANT, enable all required security features such as TPM, Secure Boot, IOMMU, and Virtualization.



Windows:

\- Install all Windows updates and optional updates.



Drivers:

\- Install the chipset driver.

\- Install the LAN driver.

\- Install any other motherboard drivers you need.

\- Install the NVIDIA driver using NVCleanstall.

\- Install any other peripheral drivers you need.



General:

\- Disable Fast Startup in "Control Panel" > "Hardware and Sound" > "Power Options" > "System Settings".

\- Disable startup apps you do not need.



IMPORTANT:

\- Some tweaks are optional and should be adjusted to your own hardware and preferences.

\- Always create a restore point or backup before making major changes.

\- Reboot after applying changes so Windows can load the new settings properly.





=====================================================================================================================================



1\. POWER MODES

\- Open the "1 Power Modes" folder and run "Install Power Mode.cmd" as administrator.

\- Choose the included ".pow" profile you want to import and activate.

\- Only use the Ryzen 9 X3D profile, "AMD Ryzen 9 x3D V2.pow", if you have an AMD Ryzen 9 X3D chip. These CPUs use a dual-CCD layout and need a different profile.

\- If you have any other AMD Ryzen CPU, use "AMD Ryzen.pow".

\- You can also create and activate the Ultimate Performance power plan from the same menu. Use this if you do not have an AMD CPU or if no custom power plan is included for your CPU, for example Intel systems.



2\. PERFORMANCE OPTIONS

\- Open the "2 Performance Options" folder and run "Apply Performance Options.cmd".

\- Choose Default, Balanced, or Optimized.

\- The pictures in the folder show what each preset changes.



3\. NVIDIA APP

\- Open the "3 Nvidia App" folder and apply the same settings shown in the pictures.

\- In the NVIDIA App, go to "Settings" > "About" and disable telemetry if available.

\- In the NVIDIA App, go to "System" > "Performance" and enable automatic tuning if it is available on your system.



4\. SYSTEM TWEAKS

\- Open the "4 System Tweaks" folder and run all ".cmd" files.



5\. NETWORKING

\- Open the "5 Networking" folder and run "Optimize Networking.cmd" as administrator.



6\. ADVANCED TWEAKS

\- Open the "6 Advanced Tweaks" folder and run "AllowScripts.cmd" as administrator first. This enables PowerShell scripts so the included .ps1 files can be executed more easily. When you are finished with the optimizer, run it again to disable the setting and restore the default behavior.

\- Run the included scripts as administrator.



7\. CTT WINUTIL DEBLOAT

\- Open PowerShell as administrator and run:

&#x20; irm "https://christitus.com/win" | iex

\- Then go to "Tweaks" and enable the options shown in the reference pictures in the "7 CTT Winutil debloat" folder.



8\. SERVICES \[CAUTION]

\- Open the "8 Services \[CAUTION]" folder and apply the service tweaks carefully.

\- Only disable services if you understand what they do and do not need them.

\- Please read the "READ ME" file in the folder before applying anything.



9\. MAINTENANCE

\- Open the "Clean system.cmd" once in a while to clean up your Windows temp files and more.



=====================================================================================================================================

