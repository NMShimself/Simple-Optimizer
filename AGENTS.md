# AGENTS.md — Simple Optimizer

## 1. Project Context & Architecture
- **Target OS:** Windows 11 (latest stable version).
- **Primary Format:** ".cmd" wrapper scripts that embed or invoke PowerShell payloads (no slop Python code; avoid standalone ".ps1" entrypoints unless explicitly requested).

## 2. Scope, Autonomy & Git Protection
- **Strict Scope:** Implement ONLY what the user requested. NEVER refactor, reformat, "clean up", or optimize unrelated code or files.
- **No Unsolicited Optimizations:** Do not rewrite working logic for style or theoretical performance unless explicitly requested.
- **Execute vs. Ask:** If the prompt is clear, implement directly. Stop and ask ONLY when:
  - requirements are genuinely ambiguous,
  - changes outside the requested file(s) or shared patterns are required,
  - a tweak is destructive, irreversible, or conflicts with another script,
  - execution on the host system is required.
- **Report, Don't Fix:** If you notice unrelated bugs or issues, list them briefly at the end of your response instead of modifying them.
- **Git Rules:** NEVER run "git commit", "git push", "git reset", "git checkout", "git restore", or switch branches. Always preserve existing uncommitted user changes.

## 3. Execution & Testing Safety (STRICT)
- **No Host Execution:** NEVER execute optimizer scripts, embedded PowerShell payloads, individual tweak commands, or tests that invoke them on the host system. This includes launching scripts merely to inspect their menus.
- **Isolated Testing:** All runtime and functional testing MUST take place in a verified, isolated Windows VM, Docker Container or sandbox. Use clean snapshots or disposable environments, prevent writable access to host files and physical devices, and disable network access unless required for the test.
- **Host Execution Exception:** Execution on the host system requires explicit, operation-specific user approval BEFORE execution. General requests to implement, fix, or test something do NOT constitute such approval.
- **Safety Requirements:** Before any approved host execution, explain the exact commands, affected system components, potential risks, backup requirements, and rollback procedure. Verify that all necessary safeguards are in place. If safe execution cannot be ensured, do NOT proceed.
- **Static Analysis:** Read-only source inspection, syntax parsing, and static analysis are permitted on the host, provided they do not execute optimizer code or modify system settings.
- **No Testing Environment:** If no suitable isolated environment is available, limit verification to static analysis and explicitly report that runtime testing was not performed. NEVER use the host system as a fallback.

## 4. Formatting, Encoding (STRICT)
- **Line Endings:** 100% **CRLF** ("\r\n"). NEVER use LF.
- **Encoding:** **UTF-8 without BOM** for all ".cmd" files (a BOM breaks line 1 in "cmd.exe").

## 5. Script & Menu Conventions
- **Read First:** Before editing, read the full target file and check related apply/restore/status paths or shared registry keys/services.
- **Menu Layout Reference:** Match this CLI menu structure:
  ```text
  ===========================================
  <Script Title>
  ===========================================

  1. <Safe/Standard Action> 
  2. <Aggressive Action> (optional)
  3. Set <Feature> to default
  4. Manual (optional)
  0. Exit

  Select Option: _
  ```
- **Instant Input (No Enter):** Menu selections MUST execute immediately on keypress without pressing Enter ("choice" in ".cmd" or "[console]::ReadKey($true)" in PowerShell). Handle invalid input cleanly.
- **Elevation & Error Handling:** Scripts modifying system settings, services, or "HKLM" registry keys MUST check for Administrator privileges at startup. Validate critical operations ("%ERRORLEVEL%" in ".cmd", "try/catch" in PowerShell) and report real failures instead of printing false success messages.
- **Reversibility & Safety:** Every system, service, or registry tweak MUST include a working restore/default path back to Windows defaults (or a verified backup). Never disable critical Windows services or break core OS functionality by default.