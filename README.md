
<div align="center">

# Simple Optimizer - by NMShimself

A very easy to navigate modular Windows 11 optimization toolkit focused on performance, responsiveness, and user control.

![Windows 11](https://img.shields.io/badge/Windows-11-0078D4?style=flat-square)
![PowerShell](https://img.shields.io/badge/PowerShell-CMD-5391FE?style=flat-square)
[![License](https://img.shields.io/badge/License-MIT-green?style=flat-square)](LICENSE)

[Features](#features) · [Getting Started](#getting-started) · [Instant Optimizer](#instant-optimizer) · [Changelog](CHANGELOG.md)

</div>

## Overview

Simple Optimizer is a collection of standalone Windows optimization scripts designed to reduce unnecessary system overhead and give users greater control over their Windows installation.

Instead of applying a single optimization preset to every system, Simple Optimizer lets users choose individual tweaks based on their hardware, preferences, and requirements.

## Features

| Category | Description |
| --- | --- |
| Power Modes | Custom power plans and CPU-specific power profiles. |
| Performance Options | Configurable Windows performance presets. |
| NVIDIA | Reference settings for the NVIDIA App and Control Panel. |
| System Tweaks | Windows settings, gaming optimizations, and system adjustments. |
| Networking | TCP/IP and network configuration tweaks. |
| Advanced Tweaks | Optional hardware-specific and advanced system adjustments. |
| Debloating | The recommended tweaks from Chris Titus Tech's WinUtil, as a script. |
| Services | Selective management of Windows and manufacturer services. |
| Maintenance | System cleanup and individually selectable maintenance tasks. |

## Getting Started

1. Download the latest `Simple-Optimizer-*.zip` archive from the [Releases](https://github.com/NMShimself/Simple-Optimizer/releases/latest) page.
2. Extract the archive to a location of your choice and open the extracted folder.
3. Read the included [README.txt](simple-optimizer/README.txt) user guide.
4. Run the scripts for the tweaks you want to apply.

### Requirements

- Windows 11
- Administrator privileges for system-level changes

## Instant Optimizer

Do not want to open every script yourself? The Instant Optimizer contains all tweaks in a single script and is a separate download.

1. Download the latest `Instant-Optimizer-*.zip` archive from the [Releases](https://github.com/NMShimself/Simple-Optimizer/releases/latest) page.
2. Extract it to a normal folder. Backups are saved next to the script, so keep that folder.
3. Run `Instant Optimizer.cmd` and choose a mode.

| Mode | Description |
| --- | --- |
| Auto (Recommended) | Applies the recommended tweaks that fit your hardware. You see what will be changed before it starts. |
| Auto All (CAUTION!) | Also turns off WebView2, CrossDeviceResume and network services, and removes OneDrive. Apps like WhatsApp, shared folders and network printers may stop working. |
| Manual (Choose Tweaks) | Goes through every area one by one. This is also where you restore backups and default settings. |

## Backup & Restore

Supported optimization scripts include backup and restore functionality to help recover previous settings.

Always create a system backup or restore point before making significant changes. Not all operations are reversible, and advanced tweaks may affect system functionality or security.

Performance improvements vary depending on hardware, software, and system configuration.

## Credits

- [Chris Titus Tech – WinUtil](https://github.com/ChrisTitusTech/winutil)

## License

Simple Optimizer is licensed under the [MIT License](LICENSE).
