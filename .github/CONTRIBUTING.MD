# Contributing to Simple Optimizer

Thanks for wanting to help improve Simple Optimizer! Keep pull requests focused and follow these rules so everything stays safe and consistent:

## Script & Formatting Rules

- **Target OS:** Windows 11 (latest stable release).
- **Format:** `.cmd` wrapper scripts (with PowerShell payloads where needed. Avoid using slop Python code).
- **Line Endings & Encoding:** Always use **CRLF** (`\r\n`) and **UTF-8 without BOM** (a BOM breaks line 1 in `cmd.exe`).
- **Menu Style:** Match the existing CLI menu layout, labels (`(Recommended)` / `(CAUTION)`), and instant keypress input without Enter.

## Safety & Quality Requirements

- **Reversibility:** Every system, service, or registry tweak **must** include a working restore/default option.
- **No Destructive Defaults:** Never disable critical Windows services or break core OS functionality by default.
- **Verify Tweaks:** Briefly explain *what* a tweak changes and link official Microsoft or vendor documentation if available. Clearly flag undocumented community tweaks.
- **Error Handling & Elevation:** Check for Administrator privileges where required and handle errors cleanly.

## Pull Requests

1. Fork the repository and create a branch for your change.
2. Keep each PR focused on one fix or feature.
3. Test your changes in a VM or test environment. Never submit untested registry or service tweaks.
