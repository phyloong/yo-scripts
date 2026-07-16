# AGENTS.md

This file provides guidance to AI coding agents when working with code in this repository.

## What this is

`yo-scripts` is a personal PowerShell configuration collection (not a buildable project). There is no build step, linter, or test suite - changes are verified by dot-sourcing the affected script in a fresh PowerShell session and invoking the function.

```powershell
pwsh -NoProfile -Command ". ./powershell/core/functions.ps1; X.WinSe 'foo'"
```

To syntax-check without executing side effects:
```powershell
pwsh -NoProfile -Command "[void][System.Management.Automation.Language.Parser]::ParseFile('./powershell/core/functions.ps1', [ref]\$null, [ref]\$null)"
```

## Loading architecture

`powershell/Microsoft.PowerShell_profile.ps1` is the entry point. To enable the project on a machine, add one line to `$PROFILE`:

```powershell
. "C:\path\to\yo-scripts\powershell\Microsoft.PowerShell_profile.ps1"
```

When dot-sourced, `$PSScriptRoot` inside it resolves to the repo's `powershell/` directory (not `$PROFILE`'s directory), so the **core scripts** load relative to the repo (the project can live anywhere). **Machine-local extras** (`.completions/`, `.profiles/`) load from next to `$PROFILE`. The entry point:

1. Sets PSReadLine options and key handlers.
2. Loops over every `*.ps1` in the `core/` subfolder under `$PSScriptRoot` (env vars, aliases, functions - no hardcoded filenames) and dot-sources them. This uses a `foreach` loop, **not** `ForEach-Object` - the latter runs its block in a child scope, so dot-sourced definitions would not persist; `foreach` runs in the current scope. Files load sorted by name.
3. Auto-loads `*.ps1` from `.completions/` and `.profiles/` subdirectories **next to `$PROFILE`** (machine-local extras - completions/fragments that vary per machine), not from the repo. `$PROFILE` is a session-scoped automatic variable (the user's profile path), independent of where this file lives.

Add a new always-loaded script by dropping it into `powershell/core/`; drop machine-local fragments into `.profiles/` (or `.completions/`) next to `$PROFILE`.

## Conventions

- **`X.` namespace:** all public functions are prefixed with `X.` (e.g. `X.WinIn`, `X.SleepTimeout`).
- **Private/helper encapsulation:** Prefer local ScriptBlocks (`$helper = { ... }`) defined inside the public function over module-level `X._Name_` functions. ScriptBlocks are truly invisible to `Get-Command`, tab-completion, and direct invocation — PowerShell's native scope isolation. Call with `& $helper $arg` (call operator). The `X._Name_` naming convention is retained only for helpers shared across multiple public functions (e.g. `X._InvokeWinget_` is shared by `X.WinIn`/`X.WinUp`/`X.WinRm`); new single-consumer helpers must use the ScriptBlock pattern. Key rules:
  - Define all `$helper = { ... }` at the top of the function body, before main logic.
  - Call with `& $helper $arg1 $arg2` — `$helper $arg` alone is treated as a string.
  - ScriptBlocks can call each other via `& $otherHelper $val` (scope chain resolves outer-defined vars).
  - Return multiple values with `return ,($a, $b)` then index `$r[0]`/`$r[1]` — never destructure with `$a, $b = ...` (causes array-flattening → duplicated values).
  - Proxy env vars need full URLs (scheme required); registry stores bare `host:port` → auto-prefix `http://` via a regex check that skips already-schemed addresses.
  - Use English comments/strings, or save as UTF-8 with BOM — PS 5.1 on Chinese Windows misreads UTF-8 no-BOM as GB2312, corrupting Chinese text.
- **Winget wrappers** (`X.WinIn` install / `X.WinUp` upgrade / `X.WinRm` uninstall / `X.WinSe` search) all route through `$script:_InvokeWinget_`, a script-level ScriptBlock that runs `winget $Subcommand @ArgsArray`. The wrapper inspects each app ID: if it contains a `.` (e.g. `Publisher.AppName`) it is treated as a canonical ID and passed via `--id <app>`; otherwise it is passed positionally as a search query. Preserve this dot-detection when modifying the wrappers. `$script:_InvokeWinget_` never auto-elevates; on non-zero exit it prints the exit code and suggests the equivalent `sudo winget <subcommand> <args>` (reconstructed from the actual invocation, **not** the `X.Win*` wrapper) for the user to run manually.
- `X.WinIn` accepts an optional `-Location`; when given alongside a dotted ID, it installs into `Location\<AppName>` via `-l` (the part after the first dot). When `-Location` is given with a non-dotted ID it is ignored (with a warning).
- `X.SwitchIm` toggles the Microsoft Pinyin IME between full and double pinyin by reading the `Enable Double Pinyin` DWORD under `HKCU:\SOFTWARE\Microsoft\InputMethod\Settings\CHS` via `Get-ItemProperty` and writing the flipped value with `New-ItemProperty -Force` (create-or-overwrite).
- `X.RegisterXiaoHe` registers the Xiaohe (小鹤) double pinyin layout as a Microsoft Pinyin user-defined scheme if not already present. User-defined schemes are stored as `UserDefinedDoublePinyinScheme<N>` values (REG_SZ, format `Name*ver*sep*layout-data`) under the same CHS settings key; the active scheme is selected by the `DoublePinyinScheme` DWORD (index 10 = first user-defined). Detection matches by the **layout content** (the segment after the name), not by name, so it reports a Xiaohe scheme registered under any name; if none matches it registers a new scheme named `XiaoHe` at the first free index.

## Commit style

Recent commits follow Conventional Commits scoped to `powershell` (e.g. `feat(powershell): ...`, `fix(powershell): ...`). Match this format for new commits.

## Environment notes

`envsetup.ps1` (in `core/`) points package mirrors at Tsinghua/HF-mirror (Rustup, Hugging Face) - these are region-specific (China) defaults; don't "fix" them to upstream URLs without reason.