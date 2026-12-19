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
  - a tweak is destructive, irreversible, or conflicts with another script.
- **Report, Don't Fix:** If you notice unrelated bugs or issues, list them briefly at the end of your response instead of modifying them.
- **Git Rules:** NEVER run "git commit", "git push", "git reset", "git checkout", "git restore", or switch branches. Always preserve existing uncommitted user changes.

## 3. Formatting, Encoding & Indentation (STRICT)
- **Line Endings:** 100% **CRLF** ("\r\n"). NEVER use LF.
- **Encoding:** **UTF-8 without BOM** for all ".cmd" files (a BOM breaks line 1 in "cmd.exe").

## 4. Script & Menu Conventions
- **Read First:** Before editing, read the full target file and check related apply/restore/status paths or shared registry keys/services.
- **Menu Layout Referrence:** Match this CLI menu structure:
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