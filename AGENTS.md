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

`powershell/DOLLAR_PROFILE.ps1` is the entry point. To enable the project on a machine, add one line to `$PROFILE`:

```powershell
. "C:\path\to\yo-scripts\powershell\DOLLAR_PROFILE.ps1"
```

When dot-sourced, `$PSScriptRoot` inside it resolves to the repo's `powershell/` directory (not `$PROFILE`'s directory), so the **core scripts** load relative to the repo (the project can live anywhere). **Machine-local extras** (`.completions/`, `.profiles/`) load from next to `$PROFILE`. The entry point:

1. Sets PSReadLine options and key handlers.
2. Loops over every `*.ps1` in the `core/` subfolder under `$PSScriptRoot` (env vars, aliases, functions - no hardcoded filenames) and dot-sources them. This uses a `foreach` loop, **not** `ForEach-Object` - the latter runs its block in a child scope, so dot-sourced definitions would not persist; `foreach` runs in the current scope. Files load sorted by name.
3. Auto-loads `*.ps1` from `.completions/` and `.profiles/` subdirectories **next to `$PROFILE`** (machine-local extras - completions/fragments that vary per machine), not from the repo. `$PROFILE` is a session-scoped automatic variable (the user's profile path), independent of where this file lives. Under PS 7 (`$PSVersionTable.PSVersion.Major -ge 6`), extras also load from the sibling `WindowsPowerShell` directory (PS 5.1's profile home, i.e. `Documents\WindowsPowerShell`), so both shells share one extras directory.

Add a new always-loaded script by dropping it into `powershell/core/`; drop machine-local fragments into `.profiles/` (or `.completions/`) next to `$PROFILE`.

## Conventions

- **`X.` namespace:** all public functions are prefixed with `X.` (e.g. `X.WinIn`, `X.SleepTimeout`).
- **Language consistency in comments:** files are written in English; keep comment-block code examples (e.g. the `<repo-path>` placeholder in `DOLLAR_PROFILE.ps1`) in English too. The README is bilingual and uses `<仓库路径>` / `<repo-path>` per language, but that's a docs convention, not a license to mix languages inside a single file.
- **Private/helper encapsulation:** Prefer local ScriptBlocks (`$helper = { ... }`) defined inside the public function over module-level `X._Name_` functions. ScriptBlocks are truly invisible to `Get-Command`, tab-completion, and direct invocation — PowerShell's native scope isolation. Call with `& $helper $arg` (call operator). The `X._Name_` naming convention is retained only for helpers shared across multiple public functions (e.g. `X._InvokeWinget_` is shared by `X.WinIn`/`X.WinUp`/`X.WinRm`); new single-consumer helpers must use the ScriptBlock pattern. Key rules:
  - Define all `$helper = { ... }` at the top of the function body, before main logic.
  - Call with `& $helper $arg1 $arg2` — `$helper $arg` alone is treated as a string.
  - ScriptBlocks can call each other via `& $otherHelper $val` (scope chain resolves outer-defined vars).
  - Return multiple values with `return ,($a, $b)` then index `$r[0]`/`$r[1]` — never destructure with `$a, $b = ...` (causes array-flattening → duplicated values).
  - Proxy env vars need full URLs (scheme required); registry stores bare `host:port` → auto-prefix `http://` via a regex check that skips already-schemed addresses.
  - Use English comments/strings, or save as UTF-8 with BOM — PS 5.1 on Chinese Windows misreads UTF-8 no-BOM as GB2312, corrupting Chinese text.
- **Winget wrappers** (`X.WinIn` install / `X.WinUp` upgrade / `X.WinRm` uninstall / `X.WinSe` search) all route through `$script:_InvokeWinget_`, a script-level ScriptBlock that runs `winget $Subcommand @ArgsArray`. The wrapper inspects each app ID: if it contains a `.` (e.g. `Publisher.AppName`) it is treated as a canonical ID and passed via `--id <app>`; otherwise it is passed positionally as a search query. Preserve this dot-detection when modifying the wrappers. `$script:_InvokeWinget_` never auto-elevates; on non-zero exit it prints the exit code and suggests the equivalent `sudo winget <subcommand> <args>` (reconstructed from the actual invocation, **not** the `X.Win*` wrapper) for the user to run manually. Every wrapper also accepts `-Verbose` to echo the exact `winget <subcommand> <args>` line (prefixed `+`, like `set -x`) before execution; the trace is gated on `$VerbosePreference` inside `_InvokeWinget_`. `X.WinSe` is advanced via `[Parameter(Mandatory)]` so `-Verbose` is its built-in common parameter; `X.WinIn`/`X.WinUp`/`X.WinRm` are deliberately kept as **simple functions** (no `[CmdletBinding()]`) with a custom `-Verbose` switch mirrored onto `$VerbosePreference`, so their existing positional binding is unchanged.
- `X.WinIn` accepts an optional `-Location`; when given alongside a dotted ID, it installs into `Location\<AppName>` via `-l` (the part after the first dot). When `-Location` is given with a non-dotted ID it is ignored (with a warning).
- `X.SwitchIm` toggles the Microsoft Pinyin IME between full and double pinyin by reading the `Enable Double Pinyin` DWORD under `HKCU:\SOFTWARE\Microsoft\InputMethod\Settings\CHS` via `Get-ItemProperty` and writing the flipped value with `New-ItemProperty -Force` (create-or-overwrite).
- `X.RegisterXiaoHe` registers the Xiaohe (小鹤) double pinyin layout as a Microsoft Pinyin user-defined scheme if not already present, and **by default also makes it the active double-pinyin scheme** by writing the `DoublePinyinScheme` DWORD (10 + scheme index; index 10 = first user-defined). Pass `-NoDefault` to register/report without changing the active scheme. User-defined schemes are stored as `UserDefinedDoublePinyinScheme<N>` values (REG_SZ, format `Name*ver*sep*layout-data`) under the same CHS settings key. Detection matches by the **layout content** (the segment after the name), not by name, so it reports a Xiaohe scheme registered under any name; if none matches it registers a new scheme named `XiaoHe` at the first free index.

## Commit style

Recent commits follow Conventional Commits scoped to `powershell` (e.g. `feat(powershell): ...`, `fix(powershell): ...`). Match this format for new commits.

## Branching & merge workflow

**Do not start this workflow (branch/commit/merge/push) unless the user has explicitly told you to.** Recording or describing the flow here does not authorize executing it on its own. Wait for an explicit user instruction before running any git operation that lands changes.

**BCMP** (Branch → Commit → Merge → Push) is a mnemonic for the four "loud" steps of this workflow. When the user says "start BCMP" or "do BCMP", they mean executing the **entire** 8-step flow below — not just the four steps those letters name. The remaining steps (verify, return to main, delete branch, confirm sync) are the quiet bookkeeping around the merge and are always part of BCMP.

Land changes on `main` via a temp branch **only when the work was done directly on `main`** (i.e. the working tree already has uncommitted changes on `main` and you need to isolate them). If you are already on a feature/topic branch, skip the temp-branch step and commit there directly.

Flow (the temp-branch steps are conditional, as above):

1. **Verify first** — never commit unverified work. For PowerShell, parse-then-smoke: syntax-check with `[System.Management.Automation.Language.Parser]::ParseFile`, then dot-source and check functions are visible / script-level helpers stay hidden / parsing behavior is unchanged. (On a 5.1-only machine use `powershell.exe -NoProfile -Command ...`; `AGENTS.md` examples use `pwsh`.)
2. **(Conditional) branch off `main`** — `git checkout -b <type>/<scope>` (e.g. `fix/code-review-cleanup`). Skip if already on a branch.
3. **Commit in logical groups** following Conventional Commits scoped to `powershell`. **When the change set is small (a handful of related files in a single session), prefer a single commit on the temp branch** before the merge — don't pre-split a small change just to mirror the file count. Splitting per-file or per-concern is for larger change sets where each unit stands on its own. Stage with explicit file paths (`git add <file>...`), **not** `git add -A`/`-A` — there are untracked/ignored local files (e.g. `.claude/`) that must never be committed.
4. **Return to `main`** — `git checkout main`.
5. **Merge with history** — `git merge --no-ff <branch> -m "Merge branch '<branch>' into main"`. `--no-ff` + an explicit message keeps the per-branch merge visible (auditable, bisectable) and matches the existing log style.
6. **Push** — `git push origin main`. If push fails (e.g. authentication error), suggest the user run `! git push origin main` manually so they can enter credentials in their terminal.
7. **Delete the branch** — `git branch -d <branch>` (safe delete, only succeeds if fully merged).
8. **Confirm sync** — `git fetch origin && git log --oneline origin/main -1` matches local `main`.

For a trivial one-liner the user asks you to commit directly, skip the ceremony and commit on `main`.

## Environment notes

`envsetup.ps1` (in `core/`) points package mirrors at Tsinghua/HF-mirror (Rustup, Hugging Face) - these are region-specific (China) defaults; don't "fix" them to upstream URLs without reason.